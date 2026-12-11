#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$RUNNER_TEMP/evidence" "$RUNNER_TEMP/output"
nix flake prefetch --json "$(nix eval --raw --file tool-probes.nix sources.applecross)" > "$RUNNER_TEMP/evidence/fixture-source.json"
fixture="$(jq -er .storePath "$RUNNER_TEMP/evidence/fixture-source.json")/$(nix eval --raw --file tool-probes.nix assetFixture)"
test -d "$fixture/AppIcon.appiconset"
echo "FIXTURE=$fixture" >> "$GITHUB_ENV"
echo "EVIDENCE=$RUNNER_TEMP/evidence" >> "$GITHUB_ENV"
echo "OUTPUT=$RUNNER_TEMP/output" >> "$GITHUB_ENV"
echo "PLATFORM=$(nix eval --raw --file tool-probes.nix platform)" >> "$GITHUB_ENV"
echo "MIN_OS=$(nix eval --raw --file tool-probes.nix deploymentTarget)" >> "$GITHUB_ENV"
if [ "$TOOL" != apple ] && [ "$TOOL" != apple27 ]; then
  nix flake prefetch --json "$(nix eval --raw --file tool-probes.nix "sources.$TOOL")" > "$RUNNER_TEMP/evidence/tool-source.json"
  mkdir "$RUNNER_TEMP/tool"
  cp -R "$(jq -er .storePath "$RUNNER_TEMP/evidence/tool-source.json")/." "$RUNNER_TEMP/tool/"
  chmod -R u+w "$RUNNER_TEMP/tool"
fi
