#!/usr/bin/env bash
# Original Archive complete unsigned payload without changing its bytes implementation; environment supplied by caller.
if [ -z "${APP_PATH:-}" ]; then
  products="$BUILD_ROOT/derived/Build/Products/Release-iphoneos"
  shopt -s nullglob
  apps=("$products"/*.app)
  test "${#apps[@]}" -eq 1
  APP_PATH="${apps[0]}"
fi
test -d "$APP_PATH"
test -f "$APP_PATH/Info.plist"
if [ "$PROFILE" != baseline ]; then
  # Inspect the original output, never mutate it.
  /usr/bin/plutil -p "$APP_PATH/Info.plist" > "$EVIDENCE/generated-info-plist.txt"
  expected=$(nix eval --raw --file ci/official-policy.nix settings.MAC_OS_X_PRODUCT_BUILD_VERSION)
  actual=$(/usr/libexec/PlistBuddy -c 'Print BuildMachineOSBuild' "$APP_PATH/Info.plist")
  printf 'expected=%s\nactual=%s\n' "$expected" "$actual" | tee "$EVIDENCE/metadata-check.txt"
  test "$actual" = "$expected"
fi
executable=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$APP_PATH/Info.plist")
test -f "$APP_PATH/$executable"
test ! -e "$APP_PATH/embedded.mobileprovision"
test ! -d "$APP_PATH/_CodeSignature"
xcrun lipo -archs "$APP_PATH/$executable" | grep -x arm64
if [ "$REFERENCE" = people-in-space ]; then
  xcrun otool -l "$APP_PATH/$executable" > "$EVIDENCE/intermediates/final-load-commands.txt"
  xcrun otool -Iv "$APP_PATH/$executable" > "$EVIDENCE/intermediates/final-indirect-symbols.txt"
fi
# Only archive ordering, uid/gid and timestamps are canonicalised.
# All app files, paths, modes, symlinks and Mach-O bytes are retained.
gnu=$(nix build --no-link --print-out-paths "$NIXPKGS#gnutar")
"$gnu/bin/tar" --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
  -cf "$EVIDENCE/payload.tar" -C "$(dirname "$APP_PATH")" "$(basename "$APP_PATH")"
"$gnu/bin/tar" --numeric-owner -tvf "$EVIDENCE/payload.tar" > "$EVIDENCE/payload-list.txt"
cd "$EVIDENCE"
shasum -a 256 payload.tar > SHA256SUMS
for ipa in PadMint-ios-unsigned.ipa Day-Showcase-ios-unsigned.ipa; do
  if [ -f "$ipa" ]; then shasum -a 256 "$ipa" >> SHA256SUMS; fi
done
cat SHA256SUMS
