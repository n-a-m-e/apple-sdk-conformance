#!/usr/bin/env bash
set -euo pipefail
bash scripts/check-run.sh
mkdir -p dependency-evidence "$RUNNER_TEMP/dependency-roots"
cp run.json dependency-evidence/identity.json
expr='import ./ci/dependency-roots.nix { plan = builtins.fromJSON (builtins.readFile ./plan.json); }'
nix eval --impure --json --expr "builtins.mapAttrs (_: ds: map (d: d.drvPath) ds) ($expr)" > dependency-evidence/derivations.json
jq -r '[.[][]] | unique[]' dependency-evidence/derivations.json > dependency-evidence/drv-paths.txt
mapfile -t drvs < dependency-evidence/drv-paths.txt
test "${#drvs[@]}" -gt 0
installables=()
for drv in "${drvs[@]}"; do installables+=("$drv^*"); done
nix build --out-link "$RUNNER_TEMP/dependency-roots/root" --print-out-paths "${installables[@]}" > dependency-evidence/roots.txt
mapfile -t roots < dependency-evidence/roots.txt
nix path-info --json --recursive "${roots[@]}" > dependency-evidence/closure.json
(cd dependency-evidence && sha256sum identity.json derivations.json drv-paths.txt roots.txt closure.json > SHA256SUMS)
