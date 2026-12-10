#!/usr/bin/env bash
# Download only the explicitly pinned upstream asset. No release fallback.
set -euo pipefail
repo=$1 tag=$2 name=$3 digest=$4 dest=$5 metadata=$6
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]
[[ "$name" != */* && "$digest" =~ ^[a-f0-9]{64}$ ]]
gh api "repos/$repo/releases/tags/$tag" > "$metadata.release.json"
jq -e --arg name "$name" --arg digest "sha256:$digest" \
  '[.assets[] | select(.name==$name and .digest==$digest)] | if length==1 then .[0] else error("pinned SDK release asset missing or digest differs") end | {id,name,digest,size,browser_download_url}' \
  "$metadata.release.json" > "$metadata"
case "${7:-download}" in
  download) curl -fL --retry 3 "$(jq -er .browser_download_url "$metadata")" -o "$dest";;
  verify-existing) test -f "$dest";;
  *) exit 1;;
esac
printf '%s  %s\n' "$digest" "$dest" | sha256sum -c -
