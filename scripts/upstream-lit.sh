#!/usr/bin/env bash
# Fresh run of the common pinned LLVM regression subset; no historical results.
set -euo pipefail
source scripts/dependencies.sh
mkdir -p evidence
suite=$(mktemp -d "$RUNNER_TEMP/macho-suite.XXXXXX")
export UPSTREAM_LIT_EXEC=$(mktemp -d "$RUNNER_TEMP/macho-exec.XXXXXX")
printf '%s\n' "$CASE_JSON" > evidence/case.json
printf '%s\n' "$GITHUB_SHA" > evidence/commit.txt
printf '%s\n' "$GITHUB_RUN_ID" > evidence/run.txt
jq -e .source <<< "$CASE_JSON" > evidence/source.json
# Fetch a complete immutable upstream tree, including the harness and all fixtures.
# Keep only source identity and fresh test results as evidence, never source copies.
nix flake prefetch --json "$(jq -er .uri evidence/source.json)" > evidence/upstream-source.json
src=$(jq -er .storePath evidence/upstream-source.json)
jq -er .hash evidence/upstream-source.json > evidence/upstream-source.nar
ln -s "$src/lld/test/MachO" "$suite/MachO"
cp tests/upstream-macho/lit.cfg.py "$suite/lit.cfg.py"
lit=(python3 "$src/llvm/utils/lit/lit.py")
tests=()
if jq -e .discover <<< "$CASE_JSON" >/dev/null; then
  tests=("$suite/MachO")
else
  while IFS= read -r file; do
    test -f "$suite/MachO/$file"
    tests+=("$suite/MachO/$file")
  done < <(jq -er '.tests[]' <<< "$CASE_JSON")
fi
test "${#tests[@]}" -gt 0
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
