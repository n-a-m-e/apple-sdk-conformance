#!/usr/bin/env bash
set -euo pipefail
variant=$1
out="$PWD/upstream-macho-results"
mkdir -p "$out" "$RUNNER_TEMP/llvm-macho/MachO" "$RUNNER_TEMP/llvm-macho-exec"
source="$RUNNER_TEMP/llvm-macho"
pin=$(jq -er .commit ci/upstream-macho-tests.json)
while read -r path; do
  mkdir -p "$source/MachO/$(dirname "$path")"
  curl --fail --silent --show-error --location --retry 3 "https://raw.githubusercontent.com/llvm/llvm-project/$pin/lld/test/MachO/$path" -o "$source/MachO/$path"
done < <(jq -r '(.tests + .support)[]' ci/upstream-macho-tests.json)
(cd "$source" && find MachO -type f -print0 | sort -z | xargs -0 sha256sum) > "$out/upstream-files.sha256"
cp tests/upstream-macho/lit.cfg.py "$source/lit.cfg.py"
cp ci/upstream-macho-tests.json "$out/source.json"
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
llvm=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_18.llvm")
lit=$(nix build --no-link --print-out-paths "$nixpkgs#python3Packages.lit")/bin/lit
case "$variant" in
  upstream) linker=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_18.lld")/bin/ld64.lld;;
  patched) linker="${SHARED_LLVM_PATH:?}/bin/ld64.lld";;
  *) exit 1;;
esac
export PATH="$(dirname "$linker"):$llvm/bin:$PATH"
test "$(command -v ld64.lld)" = "$linker"
sha256sum "$(readlink -f "$linker")" > "$out/linker.sha256"
"$linker" --version > "$out/linker-version.txt"
export UPSTREAM_LIT_EXEC="$RUNNER_TEMP/llvm-macho-exec"
# Default linker behavior: no project-specific CG_* flags. Upstream tests
# and their expected output remain untouched; fixtures are LLVM's own stubs.
"$lit" --show-tests "$source" | tee "$out/discovered.txt"
rc=0
"$lit" -v -j 2 --filter='(arch|uuid|headerpad|weak-binding)\.s$' --xunit-xml-output "$out/results.xml" --time-tests "$source" | tee "$out/lit.log" || rc=$?
echo "$rc" > "$out/lit.exit"
# Preserve diagnostic results on failures, never relabel them expected.
test -s "$out/results.xml"
exit "$rc"
