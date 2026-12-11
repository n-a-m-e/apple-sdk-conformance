#!/usr/bin/env bash
# The upstream source is copied by reprotest into its varied working directory.
# Preserve original bytes; reuse the canonical profile and package helper.
set -euo pipefail
mapfile -t flags < <(jq -r '(.flags + .metadataFlags)[]' "$PROFILE_JSON")
mapfile -t link < <(jq -r '(.openLinkFlags + .unsignedFlags + .platformFlags.simulator)[]' "$PROFILE_JSON")
common=(-target "$TARGET" "${flags[@]}" -isysroot "$SYSROOT" -F "$SYSROOT/System/Library/Frameworks")
mkdir -p handmade-ios.app
clang "${common[@]}" -c main.c -o main.o
clang "${common[@]}" "${link[@]}" --ld-path="$(command -v ld64.lld)" -L "$SYSROOT/usr/lib/swift" main.c -o handmade-ios.app/handmade-ios
# Original plist is part of the source fixture. Canonical modes are already part of packaging policy.
chmod 755 handmade-ios.app/handmade-ios
chmod 644 handmade-ios.app/Info.plist
llvm-objdump --macho --private-headers handmade-ios.app/handmade-ios > macho.txt
bash "$GITHUB_WORKSPACE/scripts/check-unsigned-macho.sh" "$TARGET" macho.txt arch
bash "$GITHUB_WORKSPACE/scripts/package-canonical-app.sh" "$PROFILE_JSON" handmade-ios.app .
# Keep the original input modes and bytes visible, but use fixed outer
# diagnostic transport metadata so only the original object/payload bytes
# are compared. The inner application archive is never altered.
stat -c '%a %n' main.o payload.tar
sha256sum main.o payload.tar
tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode=0644 -cf variation.tar main.o payload.tar
