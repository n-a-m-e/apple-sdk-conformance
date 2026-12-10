#!/usr/bin/env bash
# Only host tools are eligible; evaluate identical roots in both jobs.
set -euo pipefail
tool=$1 out=$2 mode=$3 expected=${4:-}
mkdir -p "$out"
case "$tool" in
  classic|current)
    for attr in "$tool" tapi dispatch; do
      nix eval --impure --raw --file ci/cctools-packages.nix "$attr.outPath"; echo
    done > "$out/roots.txt"
    for attr in "$tool" tapi dispatch; do
      nix eval --impure --raw --file ci/cctools-packages.nix "$attr.drvPath"; echo
    done > "$out/derivations.txt"
    ;;
  llvm18|llvm22|llvm23)
    export VERSION="${tool#llvm}"
    expr='(import ./ci/patched-llvm.nix { tool = { kind = "patched-lld"; version = builtins.getEnv "VERSION"; }; }).package'
    { nix eval --impure --raw --expr "$expr.outPath"; echo; } > "$out/roots.txt"
    { nix eval --impure --raw --expr "$expr.drvPath"; echo; } > "$out/derivations.txt"
    ;;
  *) exit 1;;
esac
if [ "$mode" = roots ]; then exit 0; fi
mapfile -t roots < "$out/roots.txt"
if [ "$mode" = consume ]; then
  for path in "${roots[@]}"; do
    if nix path-info "$path" >/dev/null 2>&1; then
      echo "Unexpected pre-existing host root: $path"; exit 1
    fi
  done
  start=$(date +%s)
  nix-store --realise --option max-jobs 0 --option builders "" "${roots[@]}"
  echo "$(($(date +%s)-start))" > "$out/elapsed-seconds.txt"
elif [ "$mode" != seed ]; then exit 1; fi
nix path-info --json --recursive "${roots[@]}" | jq -S '
  (if type=="array" then . else to_entries|map(.value+{path:.key}) end)
  | map({path,narHash,narSize,references:(.references|sort)}) | sort_by(.path)
' > "$out/closure.json"
jq -e 'length>0 and all(.[]; (.narHash|type)=="string" and (.narSize|type)=="number")' "$out/closure.json" >/dev/null
for path in "${roots[@]}"; do
  printf '%s %s\n' "$(nix hash path "$path")" "$path"
done > "$out/root-nar-hashes.txt"
if [[ "$tool" = classic || "$tool" = current ]]; then
  linker=$(find -L "${roots[0]}/bin" -maxdepth 1 -type f \( -name ld -o -name '*-ld' \) -print -quit)
  sha256sum "$linker" "${roots[1]}/bin/tapi" > "$out/executables.sha256"
else
  sha256sum "${roots[0]}/bin/ld64.lld" > "$out/executables.sha256"
fi
jq '{paths:length,rawNarBytes:([.[].narSize]|add)}' "$out/closure.json" | tee -a "$GITHUB_STEP_SUMMARY"
if [ -n "$expected" ]; then
  for file in roots.txt derivations.txt closure.json executables.sha256 root-nar-hashes.txt; do
    cmp "$expected/$file" "$out/$file"
  done
fi
