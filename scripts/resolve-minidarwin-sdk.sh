#!/usr/bin/env bash
# SDK preparation is a pure tree operation; each replica realises it independently.
set -euo pipefail
arch=$1 metadata=$2
case "$arch" in arm64|x86_64) ;; *) exit 1;; esac
repo=$(nix eval --raw --file sdks.nix candidates.minidarwin.releaseRepository)
tag=$(nix eval --raw --file sdks.nix candidates.minidarwin.release)
name=$(nix eval --raw --file sdks.nix "candidates.minidarwin.releaseAssets.$arch.name")
digest=$(nix eval --raw --file sdks.nix "candidates.minidarwin.releaseAssets.$arch.sha256")
expr="import ./ci/minidarwin-sdk.nix { arch = \"$arch\"; }"
archive=$(nix build --impure --no-link --print-out-paths --expr "($expr).archive")
bash scripts/fetch-pinned-release.sh "$repo" "$tag" "$name" "$digest" "$archive" "$metadata" verify-existing
original=$(nix build --impure --no-link --print-out-paths --expr "($expr).original")
retargeted=$(nix build --impure --no-link --print-out-paths --expr "($expr).retargeted")
jq -n --arg archive "$archive" --arg original "$original" --arg retargeted "$retargeted" \
  --arg originalHash "$(nix hash path "$original")" --arg retargetedHash "$(nix hash path "$retargeted")" \
  --arg parityRun "48651788993" \
  '{archive:$archive,original:$original,retargeted:$retargeted,originalHash:$originalHash,retargetedHash:$retargetedHash,parityRun:$parityRun}' > "$metadata.sdk.json"
