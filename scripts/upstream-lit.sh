#!/usr/bin/env bash
# Fresh original LLVM/Clang/LLD lit tests; no historical results or new toolchain build.
set -euo pipefail
source scripts/dependencies.sh
mkdir -p evidence
suite=$(mktemp -d "$RUNNER_TEMP/macho-suite.XXXXXX")
stage=setup
trap 'rc=$?; if [ "$rc" != 0 ]; then printf "%s\n" "$stage" > evidence/failure-stage.txt; fi; chmod -R u+w "$suite"; rm -rf "$suite"' EXIT
# Fetch the immutable upstream tree and retain only its actual source identity.
src=$(dependency_source "$(jq -er .source.sourceKey evidence/case.json)" "$(jq -er .source.uri evidence/case.json)" evidence/source.json)
lit=(python3 "$src/llvm/utils/lit/lit.py")
inspect=$(jq -er .source.inspectVersion evidence/case.json)
llvm=$(dependency_package "lit-llvm-$inspect" "lit-llvm-$inspect")
llvm_dev=$(dependency_package "lld-site-llvm-dev-$inspect" "lld-site-llvm-dev-$inspect" dev)
tblgen=$(dependency_package "lld-site-tblgen-$inspect" "lld-site-tblgen-$inspect")
test -x "$tblgen/bin/llvm-tblgen"
build="$suite/build"
if [ "$(jq -er .suite <<< "$CASE_JSON")" = upstream-llvm ]; then
  project=$(jq -er .project <<< "$CASE_JSON")
  directory=$(jq -er .directory <<< "$CASE_JSON")
  case "$project" in llvm|clang) ;; *) exit 2;; esac
  projects=()
  site_root="$build/test"
  if [ "$project" = clang ]; then
    clang=$(dependency_package "llvm$inspect-clang" "llvm$inspect-clang")
    "$clang/bin/clang" --version > evidence/clang-version.txt
    grep -F "clang version $(jq -er '.source.release | sub("^llvmorg-";"")' evidence/case.json)" evidence/clang-version.txt
    projects=(-DLLVM_ENABLE_PROJECTS=clang -DCLANG_INCLUDE_TESTS=ON)
    site_root="$build/tools/clang/test"
  fi
  llvm_config="$llvm_dev/bin/llvm-config"
  test -x "$llvm_config"
  release=$(jq -er .source.release evidence/case.json)
  test "$("$llvm_config" --version)" = "${release#llvmorg-}"
  targets=$("$llvm_config" --targets-built)
  assertions=$("$llvm_config" --assertion-mode)
  build_mode=$("$llvm_config" --build-mode)
  host=$("$llvm_config" --host-target)
  shared=$("$llvm_config" --shared-mode)
  [[ "$assertions" = ON || "$assertions" = OFF ]]
  [[ "$shared" = shared || "$shared" = static ]]
  { printf 'version=%s\ntargets=%s\nassertions=%s\nbuild=%s\nhost=%s\nshared=%s\n' \
      "${release#llvmorg-}" "$targets" "$assertions" "$build_mode" "$host" "$shared"; } > evidence/llvm-config.txt
  tool_paths=("$llvm" "$llvm_dev" "$tblgen")
  if [ "$project" = clang ]; then tool_paths+=("$clang"); fi
  for path in "${tool_paths[@]}"; do
    printf '%s %s\n' "$path" "$(nix hash path "$path")"
  done > evidence/llvm-tools.nar
  # Generate the original LLVM test site with its actual target/assertion inputs.
  # Do not invoke a build target: only installed package tools execute tests.
  stage=configure
  dylib=OFF; if [ "$shared" = shared ]; then dylib=ON; fi
  nix develop --no-update-lock-file "path:$PWD#$project-site-shell-$inspect" -c \
    cmake -G Ninja -S "$src/llvm" -B "$build" "${projects[@]}" \
      -DLLVM_INCLUDE_TESTS=ON -DLLVM_BUILD_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF \
      -DLLVM_ENABLE_ASSERTIONS="$assertions" -DLLVM_TARGETS_TO_BUILD="${targets// /;}" \
      -DLLVM_HOST_TRIPLE="$host" -DLLVM_DEFAULT_TARGET_TRIPLE="$host" \
      -DLLVM_LINK_LLVM_DYLIB="$dylib" -DLLVM_ENABLE_RTTI=ON -DLLVM_ENABLE_FFI=ON \
      -DLLVM_TABLEGEN="$tblgen/bin/llvm-tblgen" \
      -DLLVM_EXTERNAL_LIT="$src/llvm/utils/lit/lit.py" \
      -DCMAKE_BUILD_TYPE="$build_mode" > evidence/cmake-site.log 2>&1
  stage=inventory
  mkdir -p "$build/bin"
  for tool in "$llvm"/bin/*; do ln -s "$tool" "$build/bin/"; done
  ln -sf "$llvm_config" "$build/bin/llvm-config"
  ln -sf "$tblgen/bin/llvm-tblgen" "$build/bin/llvm-tblgen"
  for tool in llvm-mc llc llvm-objdump llvm-readobj FileCheck not count split-file; do
    test -x "$build/bin/$tool"
  done
  if [ "$project" = clang ]; then
    for tool in "$clang"/bin/*; do
      if [ ! -e "$build/bin/${tool##*/}" ]; then ln -s "$tool" "$build/bin/"; fi
    done
    test "$(readlink -f "$build/bin/clang")" = "$(readlink -f "$clang/bin/clang")"
    resource=$("$build/bin/clang" -print-resource-dir)
    test -f "$resource/include/stddef.h"
    printf '%s\n' "$resource" > evidence/clang-resource-dir.txt
  fi
  cp "$build/CMakeCache.txt" evidence/CMakeCache.txt
  cp "$site_root/lit.site.cfg.py" evidence/lit.site.cfg.py
  export PATH="$build/bin:$PATH"
else
  project=lld
  directory=MachO
  site_root="$build/test"
export LINKER_ID=$(jq -er .linker <<< "$CASE_JSON")
package=$(dependency_package "linker-$LINKER_ID" "$LINKER_ID")
export PATH="$package/bin:$llvm/bin:$PATH"
test "$(command -v ld64.lld)" = "$package/bin/ld64.lld"
sha256sum "$package/bin/ld64.lld" | awk '{print $1}' > evidence/linker.sha256
ld64.lld --version > evidence/linker-version.txt
if [ "$(jq -r .mode <<< "$CASE_JSON")" = matching ]; then
  release=$(jq -er .source.release evidence/case.json)
  grep -F "LLD ${release#llvmorg-}" evidence/linker-version.txt
fi
source scripts/linker-environment.sh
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
    -DCMAKE_BUILD_TYPE=Release > evidence/cmake-site.log 2>&1
stage=inventory
site="$build/test/lit.site.cfg.py"
test -f "$site"
# Forward only the already validated experimental runtime switches into native lit.
cat >> "$site" <<'PY'

import os
config.environment.update({k: v for k, v in os.environ.items() if k.startswith("CG_")})
PY
cp "$site" evidence/lit.site.cfg.py
mkdir -p "$build/bin" "$build/test/MachO"
for tool in ld.lld lld-link ld64.lld wasm-ld; do
  test -x "$package/bin/$tool"
  ln -s "$package/bin/$tool" "$build/bin/$tool"
done
test "$(readlink -f "$build/bin/ld64.lld")" = "$(readlink -f "$package/bin/ld64.lld")"
fi
test_root="$site_root/$directory"
mkdir -p "$test_root"
tests=()
if jq -e .discover <<< "$CASE_JSON" >/dev/null; then
  tests=("$test_root")
else
  while IFS= read -r file; do
    test -f "$src/$project/test/$directory/$file"
    tests+=("$test_root/$file")
  done < <(jq -er '.tests[]' <<< "$CASE_JSON")
fi
test "${#tests[@]}" -gt 0
"${lit[@]}" --show-tests "${tests[@]}" > evidence/discovered.txt
# Keep the full discovery inventory; native lit selects the partition.
partition=()
if jq -e '.litPartition != null' <<< "$CASE_JSON" >/dev/null; then
  partition=(--num-shards "$(jq -er .litPartition.count <<< "$CASE_JSON")" --run-shard "$(jq -er .litPartition.index <<< "$CASE_JSON")")
fi
stage=test
rc=0
"${lit[@]}" -v -j 2 --order=lexical --time-tests "${partition[@]}" --output evidence/lit.json "${tests[@]}" || rc=$?
printf '%s\n' "$rc" > evidence/lit.exit
exit "$rc"
