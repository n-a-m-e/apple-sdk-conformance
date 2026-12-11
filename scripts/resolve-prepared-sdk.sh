#!/usr/bin/env bash
# Retain original release proof and evidence format, use one Nix interface.
set -euo pipefail
sdk=$1 arch=$2 metadata=$3
case "$sdk:$arch" in minidarwin:arm64|minidarwin:x86_64|ravynos:x86_64|isim:x86_64|touchhle:x86_64) ;; *) exit 2;; esac
expr="import ./ci/prepared-sdk.nix { sdk = \"$sdk\"; arch = \"$arch\"; }"
definition=$(nix eval --json --impure --expr "($expr).metadata")
repo=$(jq -er .repo <<< "$definition")
tag=$(jq -er .tag <<< "$definition")
name=$(jq -er .name <<< "$definition")
digest=$(jq -er .sha256 <<< "$definition")
parity=$(jq -er .parityRun <<< "$definition")
archive=$(nix build --impure --no-link --print-out-paths --expr "($expr).archive")
bash scripts/fetch-pinned-release.sh "$repo" "$tag" "$name" "$digest" "$archive" "$metadata" verify-existing
original=$(nix build --impure --no-link --print-out-paths --expr "($expr).original")
if [ "$sdk" = minidarwin ]; then
  retargeted=$(nix build --impure --no-link --print-out-paths --expr "($expr).retargeted")
  jq -n --arg archive "$archive" --arg original "$original" --arg retargeted "$retargeted" \
    --arg originalHash "$(nix hash path "$original")" --arg retargetedHash "$(nix hash path "$retargeted")" --arg parityRun "$parity" \
    '{archive:$archive,original:$original,retargeted:$retargeted,originalHash:$originalHash,retargetedHash:$retargetedHash,parityRun:$parityRun}' > "$metadata.sdk.json"
else
  jq -n --arg archive "$archive" --arg original "$original" --arg originalHash "$(nix hash path "$original")" --arg parityRun "$parity" \
    '{archive:$archive,original:$original,originalHash:$originalHash,parityRun:$parityRun}' > "$metadata.sdk.json"
fi
