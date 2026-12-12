#!/usr/bin/env bash
# Fresh run of the common pinned LLVM regression subset; no historical results.
set -euo pipefail
source scripts/dependencies.sh
mkdir -p evidence
suite=$(mktemp -d "$RUNNER_TEMP/macho-suite.XXXXXX")
trap 'chmod -R u+w "$suite"; rm -rf "$suite"' EXIT
printf '%s\n' "$CASE_JSON" > evidence/case.json
jq -e .source <<< "$CASE_JSON" > evidence/source.json
# Fetch a complete immutable upstream tree, including the harness and all fixtures.
# Keep only source identity and fresh test results as evidence, never source copies.
nix flake prefetch --json "$(jq -er .uri evidence/source.json)" > evidence/upstream-source.json
src=$(jq -er .storePath evidence/upstream-source.json)
jq -er .hash evidence/upstream-source.json > evidence/upstream-source.nar
lit=(python3 "$src/llvm/utils/lit/lit.py")
export LINKER_ID=$(jq -er .linker <<< "$CASE_JSON")
package=$(dependency_package "linker-$LINKER_ID" "$LINKER_ID")
inspect=$(jq -er .inspectVersion evidence/source.json)
llvm=$(dependency_package "lit-llvm-$inspect" "lit-llvm-$inspect")
export PATH="$package/bin:$llvm/bin:$PATH"
test "$(command -v ld64.lld)" = "$package/bin/ld64.lld"
sha256sum "$package/bin/ld64.lld" | awk '{print $1}' > evidence/linker.sha256
ld64.lld --version > evidence/linker-version.txt
if [ "$(jq -r .mode <<< "$CASE_JSON")" = matching ]; then
  release=$(jq -er .release evidence/source.json)
  grep -F "LLD ${release#llvmorg-}" evidence/linker-version.txt
fi
source scripts/linker-environment.sh
registry_json linkers "$LINKER_ID" > evidence/linker.json
# Configure the upstream CMake site against the version of LLVM supplying the tests.
# The linker under test is independently selected; never rebuild it in this worker.
llvm_dev=$(dependency_package "lld-site-llvm-dev-$inspect" "lld-site-llvm-dev-$inspect")
tblgen=$(dependency_package "lld-site-tblgen-$inspect" "lld-site-tblgen-$inspect")
test -x "$tblgen/bin/llvm-tblgen"
build="$suite/build"
nix develop --no-update-lock-file "path:$PWD#lld-site-shell-$inspect" -c \
  cmake -G Ninja -S "$src/lld" -B "$build" \
    -DLLVM_DIR="$llvm_dev/lib/cmake/llvm" \
    -DLLVM_MAIN_SRC_DIR="$llvm_dev" \
    -DLLVM_INCLUDE_TESTS=ON -DLLVM_BUILD_TESTS=OFF \
    -DLLVM_EXTERNAL_LIT="$src/llvm/utils/lit/lit.py" \
    -DLLVM_TABLEGEN_EXE="$tblgen/bin/llvm-tblgen" \
    -DCMAKE_BUILD_TYPE=Release > evidence/cmake-site.log 2>&1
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
test_root="$build/test/MachO"
tests=()
if jq -e .discover <<< "$CASE_JSON" >/dev/null; then
  tests=("$test_root")
else
  while IFS= read -r file; do
    test -f "$src/lld/test/MachO/$file"
    tests+=("$test_root/$file")
  done < <(jq -er '.tests[]' <<< "$CASE_JSON")
fi
test "${#tests[@]}" -gt 0
"${lit[@]}" --show-tests "${tests[@]}" > evidence/discovered.txt
# Native lit owns scheduling and emits one original JSON report per replica.
rc=0
"${lit[@]}" -v -j 2 --order=lexical --output evidence/lit.json "${tests[@]}" || rc=$?
printf '%s\n' "$rc" > evidence/lit.exit
exit "$rc"
