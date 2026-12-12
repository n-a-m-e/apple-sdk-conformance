#!/usr/bin/env bash
# Fresh run of the common pinned LLVM regression subset; no historical results.
set -euo pipefail
source scripts/dependencies.sh
mkdir -p evidence
suite=$(mktemp -d "$RUNNER_TEMP/macho-suite.XXXXXX")
export UPSTREAM_LIT_EXEC=$(mktemp -d "$RUNNER_TEMP/macho-exec.XXXXXX")
trap 'chmod -R u+w "$suite"; rm -rf "$suite" "$UPSTREAM_LIT_EXEC"' EXIT
printf '%s\n' "$CASE_JSON" > evidence/case.json
printf '%s\n' "$GITHUB_SHA" > evidence/commit.txt
printf '%s\n' "$GITHUB_RUN_ID" > evidence/run.txt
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
configuration=$(jq -er .configuration <<< "$CASE_JSON")
case "$configuration" in
  upstream)
    # Use LLVM's documented standalone LLD CMake route with installed LLVM.
    # Point LLVM_MAIN_SRC_DIR at the installed development tree (rather than
    # the monorepo LLVM source) so standalone CMake uses external lit and does
    # not require the uninstalled llvm_gtest build target.
    llvm_dev=$(dependency_package lld-site-llvm-dev lld-site-llvm-dev)
    tblgen=$(dependency_package lld-site-tblgen lld-site-tblgen)
    test -x "$tblgen/bin/llvm-tblgen"
    build="$suite/build"
    nix develop --impure --expr '(import ./ci/packages.nix {}).lld-site-shell' -c \
      cmake -G Ninja -S "$src/lld" -B "$build" \
        -DLLVM_DIR="$llvm_dev/lib/cmake/llvm" \
        -DLLVM_MAIN_SRC_DIR="$llvm_dev" \
        -DLLVM_INCLUDE_TESTS=ON -DLLVM_BUILD_TESTS=OFF \
        -DLLVM_EXTERNAL_LIT="$src/llvm/utils/lit/lit.py" \
        -DLLVM_TABLEGEN_EXE="$tblgen/bin/llvm-tblgen" \
        -DCMAKE_BUILD_TYPE=Release > evidence/cmake-site.log 2>&1
    test -f "$build/test/lit.site.cfg.py"
    cp "$build/test/lit.site.cfg.py" evidence/lit.site.cfg.py
    # Do not build LLD here; test exactly the independent selected package.
    mkdir -p "$build/bin" "$build/test/MachO"
    for tool in ld.lld lld-link ld64.lld wasm-ld; do
      test -x "$package/bin/$tool"
      ln -s "$package/bin/$tool" "$build/bin/$tool"
    done
    test "$(readlink -f "$build/bin/ld64.lld")" = "$(readlink -f "$package/bin/ld64.lld")"
    test_root="$build/test/MachO"
    ;;
  standalone)
    # Native lit resolves input paths with realpath on Linux. Copy the upstream
    # subtree into disposable scratch so explicit paths use this site, not the
    # upstream source tree site. No copied source is committed or uploaded.
    cp -a "$src/lld/test/MachO" "$suite/MachO"
    cp tests/upstream-macho/lit.cfg.py "$suite/lit.cfg.py"
    test_root="$suite/MachO"
    ;;
  *) exit 2;;
esac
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
rc=0
count=$(jq -er .numShards <<< "$CASE_JSON")
for (( shard=1; shard<=count; shard++ )); do
  status=0
  "${lit[@]}" -v -j 2 --order=lexical --num-shards "$count" --run-shard "$shard" --output "evidence/lit-$shard.json" --xunit-xml-output "evidence/lit-$shard.xml" "${tests[@]}" >> evidence/lit.log 2>&1 || status=$?
  printf '%s\n' "$status" > "evidence/lit-$shard.exit"
  if [ "$status" != 0 ]; then rc=1; fi
done
printf '%s\n' "$rc" > evidence/lit.exit
cat evidence/lit.log
exit "$rc"
