#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$RUNNER_TEMP/evidence" "$RUNNER_TEMP/source"
nix eval --json --file sdks.nix "candidates.$SDK" > "$RUNNER_TEMP/evidence/candidate.json"
if [ "$FAMILY" != additional ] || [ "$SDK" != zig-darwin ]; then
  nix flake prefetch --json "$(jq -er .source "$RUNNER_TEMP/evidence/candidate.json")" > "$RUNNER_TEMP/evidence/source.json"
  cp -R "$(jq -er .storePath "$RUNNER_TEMP/evidence/source.json")/." "$RUNNER_TEMP/source/"
  chmod -R u+w "$RUNNER_TEMP/source"
fi
echo "NIXPKGS=$(nix eval --raw --file sdks.nix nixpkgs)" >> "$GITHUB_ENV"
echo "EVIDENCE=$RUNNER_TEMP/evidence" >> "$GITHUB_ENV"
echo "SOURCE=$RUNNER_TEMP/source" >> "$GITHUB_ENV"
if [ "$FAMILY" = additional ]; then
  mkdir -p "$RUNNER_TEMP/output"
  echo "OUTPUT=$RUNNER_TEMP/output" >> "$GITHUB_ENV"
  if [ "$SCOPE" = macos-native ]; then
    nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.tinygo-macos.source)" > "$RUNNER_TEMP/evidence/fixture.json"
    echo "FIXTURE=$(jq -er .storePath "$RUNNER_TEMP/evidence/fixture.json")/test" >> "$GITHUB_ENV"
  else
    nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.isim.source)" > "$RUNNER_TEMP/evidence/fixture.json"
    echo "FIXTURE=$(jq -er .storePath "$RUNNER_TEMP/evidence/fixture.json")/isim/samples/HelloCounter/HelloCounter" >> "$GITHUB_ENV"
  fi
fi
