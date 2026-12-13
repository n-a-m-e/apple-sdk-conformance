#!/usr/bin/env bash
# Fresh original LLVM/Clang/LLD lit tests; no historical results or new toolchain build.
set -euo pipefail
lit=(python3 "$src/llvm/utils/lit/lit.py")
inspect=$(jq -er .source.inspectVersion evidence/case.json)
llvm=$(dependency_package "lit-llvm-$inspect")
llvm_dev=$(dependency_package "lld-site-llvm-dev-$inspect" dev)
tblgen=$(dependency_package "lld-site-tblgen-$inspect")
build="$CASE_TMP/build"
if [ "$(jq -er .suite evidence/case.json)" = upstream-llvm ]; then
  project=$(jq -er .project evidence/case.json)
  directory=$(jq -er .directory evidence/case.json)
  case "$project" in llvm|clang) ;; *) exit 2;; esac
  projects=()
  site_root="$build/test"
  if [ "$project" = clang ]; then
    clang=$(dependency_package "llvm$inspect-clang")
    "$clang/bin/clang" --version > evidence/clang-version.txt
    projects=(-DLLVM_ENABLE_PROJECTS=clang -DCLANG_INCLUDE_TESTS=ON)
    site_root="$build/tools/clang/test"
  fi
  llvm_config="$llvm_dev/bin/llvm-config"
  # llvm-config emits these fields in argument order, with shared-mode last.
  "$llvm_config" --version --targets-built --assertion-mode --build-mode \
    --host-target --has-rtti --shared-mode > evidence/llvm-config.txt
  mapfile -t config < evidence/llvm-config.txt
  test "${#config[@]}" = 7
  targets=${config[1]}
  [[ "${config[2]}" = ON || "${config[2]}" = OFF ]]
  dylib=OFF; if [ "${config[6]}" = shared ]; then dylib=ON; else test "${config[6]}" = static; fi
  tool_paths=("$llvm" "$llvm_dev" "$tblgen")
  if [ "$project" = clang ]; then tool_paths+=("$clang"); fi
  nix path-info --json "${tool_paths[@]}" > evidence/llvm-tools.json
  # Generate the original LLVM test site with its actual target/assertion inputs.
  # Do not invoke a build target: only installed package tools execute tests.
  stage=configure
  nix develop --no-update-lock-file "path:$PWD#$project-site-shell-$inspect" -c \
    cmake -G Ninja -S "$src/llvm" -B "$build" "${projects[@]}" \
      -DLLVM_INCLUDE_TESTS=ON -DLLVM_BUILD_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF \
      -DLLVM_ENABLE_ASSERTIONS="${config[2]}" -DLLVM_TARGETS_TO_BUILD="${targets// /;}" \
      -DLLVM_HOST_TRIPLE="${config[4]}" -DLLVM_DEFAULT_TARGET_TRIPLE="${config[4]}" \
      -DLLVM_LINK_LLVM_DYLIB="$dylib" -DLLVM_ENABLE_RTTI="${config[5]}" -DLLVM_ENABLE_FFI=ON \
      -DLLVM_TABLEGEN="$tblgen/bin/llvm-tblgen" \
      -DLLVM_EXTERNAL_LIT="$src/llvm/utils/lit/lit.py" \
      -DCMAKE_BUILD_TYPE="${config[3]}"
  stage=inventory
  mkdir -p "$build/bin"
  ln -s "$llvm"/bin/* "$build/bin/"
  ln -sf "$llvm_config" "$build/bin/llvm-config"
  ln -sf "$tblgen/bin/llvm-tblgen" "$build/bin/llvm-tblgen"
  if [ "$project" = clang ]; then
    for tool in "$clang"/bin/*; do
      if [ ! -e "$build/bin/${tool##*/}" ]; then ln -s "$tool" "$build/bin/"; fi
    done
    ln -sf "$clang/bin/clang" "$build/bin/clang"
    "$build/bin/clang" -print-resource-dir > evidence/clang-resource-dir.txt
    test -f "$(cat evidence/clang-resource-dir.txt)/include/stddef.h"
  fi
  cp "$build/CMakeCache.txt" evidence/CMakeCache.txt
  cp "$site_root/lit.site.cfg.py" evidence/lit.site.cfg.py
  export PATH="$build/bin:$PATH"
else
  project=lld
  directory=MachO
  site_root="$build/test"
package=$(dependency_package "$(jq -er .linker evidence/case.json)")
export PATH="$package/bin:$llvm/bin:$PATH"
sha256sum "$package/bin/ld64.lld" > evidence/linker.sha256
"$package/bin/ld64.lld" --version > evidence/linker-version.txt
# Configure the upstream CMake site against the version of LLVM supplying the tests.
# The linker under test is independently selected; never rebuild it in this worker.
stage=configure
nix develop --no-update-lock-file "path:$PWD#lld-site-shell-$inspect" -c \
  cmake -G Ninja -S "$src/lld" -B "$build" \
    -DLLVM_DIR="$llvm_dev/lib/cmake/llvm" \
    -DLLVM_MAIN_SRC_DIR="$llvm_dev" \
    -DLLVM_INCLUDE_TESTS=ON -DLLVM_BUILD_TESTS=OFF \
    -DLLVM_EXTERNAL_LIT="$src/llvm/utils/lit/lit.py" \
    -DLLVM_TABLEGEN_EXE="$tblgen/bin/llvm-tblgen" \
    -DCMAKE_BUILD_TYPE=Release
stage=inventory
site="$build/test/lit.site.cfg.py"
# Forward only the already validated experimental runtime switches into native lit.
cat >> "$site" <<'PY'

import os
config.environment.update({k: v for k, v in os.environ.items() if k.startswith("CG_")})
PY
cp "$site" evidence/lit.site.cfg.py
mkdir -p "$build/bin" "$build/test/MachO"
ln -s "$package"/bin/{ld.lld,lld-link,ld64.lld,wasm-ld} "$build/bin/"
fi
test_root="$site_root/$directory"
mkdir -p "$test_root"
tests=()
if jq -e .discover evidence/case.json >/dev/null; then
  tests=("$test_root")
  "${lit[@]}" --show-tests "${tests[@]}" > evidence/discovered.txt
else
  mapfile -t files < <(jq -er '.tests[]' evidence/case.json)
  tests=("${files[@]/#/$test_root/}")
fi
stage=test
"${lit[@]}" -v -j 2 --order=lexical --time-tests --output evidence/lit.json "${tests[@]}"
