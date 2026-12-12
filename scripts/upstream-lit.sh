#!/usr/bin/env bash
# Fresh run of the common pinned LLVM regression subset; no historical results.
set -euo pipefail
source scripts/dependencies.sh
mkdir -p evidence "$RUNNER_TEMP/macho-suite/MachO" "$RUNNER_TEMP/macho-exec"
printf '%s\n' "$CASE_JSON" > evidence/case.json
printf '%s\n' "$GITHUB_SHA" > evidence/commit.txt
printf '%s\n' "$GITHUB_RUN_ID" > evidence/run.txt
jq -e .source <<< "$CASE_JSON" > evidence/source.json
pin=$(jq -er .commit evidence/source.json)
suite="$RUNNER_TEMP/macho-suite"
while IFS= read -r file; do
  mkdir -p "$suite/MachO/$(dirname "$file")"
  curl --fail --silent --show-error --location --retry 3 "https://raw.githubusercontent.com/llvm/llvm-project/$pin/lld/test/MachO/$file" -o "$suite/MachO/$file"
done < <(jq -r --argjson selected "$(jq -c .tests <<< "$CASE_JSON")" '($selected+.support)[]' evidence/source.json)
(cd "$suite" && find MachO -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum) > evidence/upstream-files.sha256
cp tests/upstream-macho/lit.cfg.py "$suite/lit.cfg.py"
export LINKER_ID=$(jq -er .linker <<< "$CASE_JSON")
nixpkgs=$(pinned_nixpkgs)
package=$(dependency_build "linker-$LINKER_ID" --impure --expr 'import ./ci/linker-package.nix { id = builtins.getEnv "LINKER_ID"; }')
inspect=$(jq -er .inspectVersion evidence/source.json)
llvm=$(dependency_build "lit-llvm-$inspect" "$nixpkgs#llvmPackages_$inspect.llvm")
lit=$(dependency_build lit "$nixpkgs#python3Packages.lit")/bin/lit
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
export UPSTREAM_LIT_EXEC="$RUNNER_TEMP/macho-exec"
"$lit" --show-tests "$suite" > evidence/discovered.txt
rc=0
count=$(jq -er .numShards <<< "$CASE_JSON")
for (( shard=1; shard<=count; shard++ )); do
  status=0
  "$lit" -v -j 2 --order=lexical --num-shards "$count" --run-shard "$shard" --xunit-xml-output "evidence/lit-$shard.xml" "$suite" >> evidence/lit.log 2>&1 || status=$?
  printf '%s\n' "$status" > "evidence/lit-$shard.exit"
  if [ "$status" != 0 ]; then rc=1; fi
done
printf '%s\n' "$rc" > evidence/lit.exit
cat evidence/lit.log
exit "$rc"
