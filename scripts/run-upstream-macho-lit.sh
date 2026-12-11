#!/usr/bin/env bash
set -euo pipefail
variant=$1 version=$2 profile=$3 suite=${4:-cross18}
out="$PWD/upstream-macho-results"
mkdir -p "$out" "$RUNNER_TEMP/llvm-macho/MachO" "$RUNNER_TEMP/llvm-macho-exec"
source="$RUNNER_TEMP/llvm-macho"
case "$suite" in
  cross18) jq '{commit,release,tests,support}' ci/upstream-macho-tests.json > "$out/source.json"; inspect_version=18;;
  matching)
    jq -e --arg v "$version" '. as $r | .matching[$v] + {tests:($r.tests+$r.matchingAdditional),support:$r.support} | select(.commit!=null)' ci/upstream-macho-tests.json > "$out/source.json"
    inspect_version=$version;;
  *) exit 1;;
esac
pin=$(jq -er .commit "$out/source.json")
while read -r path; do
  mkdir -p "$source/MachO/$(dirname "$path")"
  curl --fail --silent --show-error --location --retry 3 "https://raw.githubusercontent.com/llvm/llvm-project/$pin/lld/test/MachO/$path" -o "$source/MachO/$path"
done < <(jq -r '(.tests + .support)[]' "$out/source.json")
(cd "$source" && find MachO -type f -print0 | sort -z | xargs -0 sha256sum) > "$out/upstream-files.sha256"
cp tests/upstream-macho/lit.cfg.py "$source/lit.cfg.py"
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
llvm=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_${inspect_version}.llvm")
lit=$(nix build --no-link --print-out-paths "$nixpkgs#python3Packages.lit")/bin/lit
case "$variant:$version:$profile:$suite" in
  upstream:18:default:cross18|patched:18:default:cross18|patched:18:layout:cross18|patched:22:layout:cross18|patched:23:layout:cross18|upstream:22:default:matching|upstream:23:default:matching|patched:22:layout:matching|patched:23:layout:matching) ;;
  *) exit 1;;
esac
case "$variant" in
  upstream) linker=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_${version}.lld")/bin/ld64.lld;;
  patched) linker="${SHARED_LLVM_PATH:?}/bin/ld64.lld";;
  *) exit 1;;
esac
export PATH="$(dirname "$linker"):$llvm/bin:$PATH"
test "$(command -v ld64.lld)" = "$linker"
sha256sum "$(readlink -f "$linker")" > "$out/linker.sha256"
"$linker" --version > "$out/linker-version.txt"
if [ "$suite" = matching ]; then
  release=$(jq -er .release "$out/source.json")
  expected=${release#llvmorg-}
  actual=$(nix eval --raw "$nixpkgs#llvmPackages_${version}.lld.version")
  printf 'expected=%s\nactual=%s\n' "$expected" "$actual" | tee "$out/release-check.txt"
  test "$actual" = "$expected"
  grep -F "LLD $expected" "$out/linker-version.txt"
fi
export UPSTREAM_LIT_EXEC="$RUNNER_TEMP/llvm-macho-exec"
# Test the same upstream expectations with the actual project layout switches
# as a separate diagnostic configuration. Never mark deviations as XFAIL.
if [ "$profile" = layout ]; then
  export CG_COMPACT_LAST_UNWIND=8 CG_PAGE_LINKEDIT=1 CG_STUBS_FIRST=1 CG_MODERN_COMMAND_ORDER=1 CG_SOURCE_VERSION=1 CG_LOCAL_SINGLETON_ENCODINGS=1 CG_ALIGN_UNWIND_PAGE=1 CG_SORT_SYMBOL_STRINGS=1 CG_CHAINED_EMPTY_STRING=1 CG_POSTORDER_TRIE=1 CG_BIND_ONLY_OFFSET_POINTERS=1 CG_MODERN_DYLIB_TIMESTAMP=1
fi
printf '%s\n' "$variant:$version:$profile:$suite" > "$out/configuration.txt"
env | LC_ALL=C sort | grep '^CG_' > "$out/layout-switches.txt" || test "$profile" = default
"$lit" --show-tests "$source" | tee "$out/discovered.txt"
rc=0
for shard in 1 2; do
  "$lit" -v -j 2 --order=lexical --num-shards=2 --run-shard="$shard" --xunit-xml-output "$out/shard-$shard.xml" --time-tests "$source" | tee "$out/shard-$shard.log" || rc=$?
done
echo "$rc" > "$out/lit.exit"
python3 scripts/report-upstream-lit-shards.py "$out" | tee "$out/results.json"
exit "$rc"
