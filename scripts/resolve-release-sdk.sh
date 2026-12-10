#!/usr/bin/env bash
# Only the three release-backed original SDK trees qualified in run 48653376059.
set -euo pipefail
sdk=$1 metadata=$2
case "$sdk" in ravynos|isim|touchhle) ;; *) exit 1;; esac
definition=$(nix eval --json --file ci/release-sdk-sources.nix "$sdk")
repo=$(jq -er .repo <<< "$definition")
tag=$(jq -er .tag <<< "$definition")
name=$(jq -er .name <<< "$definition")
digest=$(jq -er .sha256 <<< "$definition")
expr="import ./ci/release-sdk.nix { sdk = \"$sdk\"; }"
archive=$(nix build --impure --no-link --print-out-paths --expr "($expr).archive")
bash scripts/fetch-pinned-release.sh "$repo" "$tag" "$name" "$digest" "$archive" "$metadata" verify-existing
original=$(nix build --impure --no-link --print-out-paths --expr "($expr).original")
jq -n --arg archive "$archive" --arg original "$original" --arg originalHash "$(nix hash path "$original")" --arg parityRun "48653376059" \
  '{archive:$archive,original:$original,originalHash:$originalHash,parityRun:$parityRun}' > "$metadata.sdk.json"
