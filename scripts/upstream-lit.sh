#!/usr/bin/env bash
# Fresh run of the common pinned LLVM regression subset; no historical results.
set -euo pipefail
mkdir -p evidence "$RUNNER_TEMP/macho-suite/MachO" "$RUNNER_TEMP/macho-exec"
printf '%s\n' "$CASE_JSON" > evidence/case.json
printf '%s\n' "$GITHUB_SHA" > evidence/commit.txt
printf '%s\n' "$GITHUB_RUN_ID" > evidence/run.txt
cp tests/upstream-macho/suite.json evidence/source.json
pin=$(jq -er .commit evidence/source.json)
suite="$RUNNER_TEMP/macho-suite"
while IFS= read -r file; do
  mkdir -p "$suite/MachO/$(dirname "$file")"
  curl --fail --silent --show-error --location --retry 3 "https://raw.githubusercontent.com/llvm/llvm-project/$pin/lld/test/MachO/$file" -o "$suite/MachO/$file"
done < <(jq -r '(.tests+.support)[]' evidence/source.json)
(cd "$suite" && find MachO -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum) > evidence/upstream-files.sha256
cp tests/upstream-macho/lit.cfg.py "$suite/lit.cfg.py"
export LINKER_ID=$(jq -er .linker <<< "$CASE_JSON")
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
package=$(nix build --impure --no-link --print-out-paths --expr 'import ./ci/linker-package.nix { id = builtins.getEnv "LINKER_ID"; }')
llvm=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_18.llvm")
lit=$(nix build --no-link --print-out-paths "$nixpkgs#python3Packages.lit")/bin/lit
export PATH="$package/bin:$llvm/bin:$PATH"
test "$(command -v ld64.lld)" = "$package/bin/ld64.lld"
sha256sum "$package/bin/ld64.lld" | awk '{print $1}' > evidence/linker.sha256
ld64.lld --version > evidence/linker-version.txt
source scripts/modern-layout-environment.sh
env | grep '^CG_' | sort > evidence/switches.txt
export UPSTREAM_LIT_EXEC="$RUNNER_TEMP/macho-exec"
"$lit" --show-tests "$suite" > evidence/discovered.txt
rc=0
"$lit" -v -j 2 --order=lexical --xunit-xml-output evidence/lit.xml "$suite" > evidence/lit.log 2>&1 || rc=$?
printf '%s\n' "$rc" > evidence/lit.exit
cat evidence/lit.log
(cd evidence && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
exit "$rc"
