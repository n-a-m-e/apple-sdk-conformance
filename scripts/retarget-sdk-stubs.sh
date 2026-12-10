#!/usr/bin/env bash
# Rewrite only upstream platform declarations, not exports or reference metadata.
set -euo pipefail
root=$1
test -d "$root"
find "$root" -type f -name '*.tbd' -print0 | while IFS= read -r -d '' f; do
  sed -E '/targets:|platform:/ {s/x86_64-macos/x86_64-ios-simulator/g; s/arm64-macos/arm64-ios/g; s/platform:[[:space:]]*macosx?$/platform: ios/;}' "$f" > "$f.tmp"
  mv "$f.tmp" "$f"
done
