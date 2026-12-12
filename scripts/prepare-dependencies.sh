#!/usr/bin/env bash
# Seed and independent consumer use the same derivations, not imported app products.
set -euo pipefail
mode="${1:-seed}"
out="${2:-dependency-evidence}"
case "$mode" in seed|consume|matrix-seed) ;; *) exit 2;; esac
bash scripts/check-run.sh
mkdir -p "$out" "$RUNNER_TEMP/dependency-roots"
cp run.json "$out/identity.json"
expr='import ./ci/dependency-roots.nix { plan = builtins.fromJSON (builtins.readFile ./plan.json); }'
nix eval --impure --json --expr "builtins.mapAttrs (_: ds: map (d: { inherit (d) drvPath outputName outPath; }) ds) ($expr)" | jq -S . > "$out/derivations.json"
jq -r '[.[][] | .drvPath + "^" + .outputName] | unique[]' "$out/derivations.json" > "$out/drv-paths.txt"
jq -r '[.[][] | .outPath] | unique[]' "$out/derivations.json" > "$out/roots.txt"
mapfile -t drvs < "$out/drv-paths.txt"
mapfile -t roots < "$out/roots.txt"
test "${#drvs[@]}" -gt 0
if [ "$mode" = consume ]; then
  (cd seed && sha256sum --strict -c SHA256SUMS)
  for file in identity.json derivations.json drv-paths.txt roots.txt; do cmp "seed/$file" "$out/$file"; done
  : > "$out/absent-before.txt"
  : > "$out/present-before.txt"
  for root in "${roots[@]}"; do
    if nix path-info "$root" >/dev/null 2>&1; then printf '%s\n' "$root" >> "$out/present-before.txt"
    else printf '%s\n' "$root" >> "$out/absent-before.txt"; fi
  done
  test -s "$out/absent-before.txt" # Otherwise no substitution was demonstrated.
  # Never allow an independent cache proof to silently build missing derivations.
  nix build --option max-jobs 0 --option builders "" --out-link "$RUNNER_TEMP/dependency-roots/root" "${drvs[@]}"
elif [ "$mode" = matrix-seed ]; then
  nix build --option max-jobs 0 --option builders "" --out-link "$RUNNER_TEMP/dependency-roots/root" "${drvs[@]}"
else
  nix build --out-link "$RUNNER_TEMP/dependency-roots/root" "${drvs[@]}"
fi
nix path-info --json --recursive "${roots[@]}" | jq -S '
  (if type=="array" then . else to_entries|map(.value+{path:.key}) end)
  | map({path,narHash,narSize,references:(.references|sort)}) | sort_by(.path)
' > "$out/closure.json"
jq -e 'length>0 and all(.[]; (.narHash|type)=="string" and (.narSize|type)=="number")' "$out/closure.json" >/dev/null
for root in "${roots[@]}"; do
  printf '%s %s\n' "$(nix hash path "$root")" "$root"
done > "$out/root-nar-hashes.txt"
: > "$out/executables.sha256"
for root in "${roots[@]}"; do
  if [ -d "$root/bin" ]; then
    find -L "$root/bin" -maxdepth 1 -type f \( -name clang -o -name ld64.lld -o -name ld64.mold -o -name '*-ld' -o -name tapi \) -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum >> "$out/executables.sha256"
  fi
done
if [ "$mode" = consume ]; then
  for file in closure.json root-nar-hashes.txt executables.sha256; do cmp "seed/$file" "$out/$file"; done
  echo 'Independent dependency substitution: local builds disabled; root NARs, closure and executable hashes match.' >> "$GITHUB_STEP_SUMMARY"
elif [ "$(jq -er .cacheBackend plan.json)" = hestia ]; then
  # Existing/substituted roots may not trigger a post-build hook.
  test -n "$HESTIA_BIN" && test -n "$HESTIA_SOCKET"
  "$HESTIA_BIN" hook --socket "$HESTIA_SOCKET" "${roots[@]}"
  "$HESTIA_BIN" drain --socket "$HESTIA_SOCKET" --timeout 600
fi
(cd "$out" && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
