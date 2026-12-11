#!/usr/bin/env bash
# Exact pinned prefetch and writable copy shared by probe and assembly routes.
set -euo pipefail
uri=$1 destination=$2 manifest=$3
test -d "$destination"
nix flake prefetch --json "$uri" > "$manifest"
cp -R "$(jq -er .storePath "$manifest")/." "$destination/"
chmod -R u+w "$destination"
