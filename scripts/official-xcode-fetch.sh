#!/usr/bin/env bash
set -euo pipefail
pin=$(jq -ce --arg ref "$REFERENCE" '.[$ref]' ci/official-sources.json)
uri=$(jq -r '"github:" + .owner + "/" + .repo + "/" + .rev' <<< "$pin")
nix flake prefetch --json "$uri" > "$BUILD_ROOT/evidence/reference-source.json"
test "$(jq -er .hash "$BUILD_ROOT/evidence/reference-source.json")" = "$(jq -er .narHash <<< "$pin")"
source=$(jq -er .storePath "$BUILD_ROOT/evidence/reference-source.json")
jq -r '.rev, .narHash' <<< "$pin" > "$BUILD_ROOT/evidence/source-identity.txt"
mkdir -p "$BUILD_ROOT/reference"
cp -R "$source/." "$BUILD_ROOT/reference/"
chmod -R u+w "$BUILD_ROOT/reference"
echo "SOURCE_DIR=$BUILD_ROOT/reference" >> "$GITHUB_ENV"
echo "GRADLE_USER_HOME=$BUILD_ROOT/gradle" >> "$GITHUB_ENV"
echo "KONAN_DATA_DIR=$BUILD_ROOT/konan" >> "$GITHUB_ENV"
