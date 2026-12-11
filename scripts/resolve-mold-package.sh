#!/usr/bin/env bash
# Realise the pinned host package; keep existing evidence interfaces.
set -euo pipefail
profile=$1
case "$profile" in uuid|handmade|synthetic) ;; *) exit 2;; esac
expr="import ./ci/mold-package.nix { profile = \"$profile\"; }"
mkdir -p evidence
pin=$(nix eval --impure --raw --expr "($expr).sourcePin")
nix flake prefetch --json "$pin" > evidence/source.json
test "$(jq -er .hash evidence/source.json)" = "$(nix eval --impure --raw --expr "($expr).sourceHash")"
package=$(nix build --impure --no-link --print-out-paths -L --expr "($expr).package")
printf '%s\n' "$package" > evidence/package-path.txt
nix eval --impure --json --expr "($expr).patches" > evidence/patch-plan.json
while IFS= read -r patch; do
  sha256sum "scripts/$patch"
  if [ "$patch" = patch-apple-metadata-compat.py ]; then sha256sum ci/apple-metadata-compatibility.json; fi
done < <(jq -r '.[]' evidence/patch-plan.json) > evidence/patch.sha256
cp "$package/share/mold-evidence/Cargo.lock" evidence/mold.Cargo.lock
if [ "$profile" = synthetic ]; then
  test "${APPLE_METADATA_COMPAT:-0}" = 1
  cp "$package/share/mold-evidence/metadata-compatibility.json" evidence/
else
  test "${APPLE_METADATA_COMPAT:-0}" = 0
fi
