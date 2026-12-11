#!/usr/bin/env bash
set -euo pipefail
variant=$1 version=$2 profile=$3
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
case "$variant:$version:$profile" in
  upstream:18:default|patched:18:default|patched:18:layout|patched:22:layout|patched:23:layout) ;;
  *) exit 1;;
esac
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
# Test the same upstream expectations with the actual project layout switches
# as a separate diagnostic configuration. Never mark deviations as XFAIL.
if [ "$profile" = layout ]; then
  export CG_COMPACT_LAST_UNWIND=8 CG_PAGE_LINKEDIT=1 CG_STUBS_FIRST=1 CG_MODERN_COMMAND_ORDER=1 CG_SOURCE_VERSION=1 CG_LOCAL_SINGLETON_ENCODINGS=1 CG_ALIGN_UNWIND_PAGE=1 CG_SORT_SYMBOL_STRINGS=1 CG_CHAINED_EMPTY_STRING=1 CG_POSTORDER_TRIE=1 CG_BIND_ONLY_OFFSET_POINTERS=1 CG_MODERN_DYLIB_TIMESTAMP=1
fi
printf '%s\n' "$variant:$version:$profile" > "$out/configuration.txt"
env | LC_ALL=C sort | grep '^CG_' > "$out/layout-switches.txt" || test "$profile" = default
"$lit" --show-tests "$source" | tee "$out/discovered.txt"
rc=0
for shard in 1 2; do
  "$lit" -v -j 2 --order=lexical --filter='(arch|uuid|headerpad|weak-binding)\.s$' --num-shards=2 --run-shard="$shard" --xunit-xml-output "$out/shard-$shard.xml" --time-tests "$source" | tee "$out/shard-$shard.log" || rc=$?
done
echo "$rc" > "$out/lit.exit"
python3 scripts/report-upstream-lit-shards.py "$out" | tee "$out/results.json"
exit "$rc"
