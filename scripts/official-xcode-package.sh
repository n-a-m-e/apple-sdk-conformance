#!/usr/bin/env bash
# Inspect and archive the complete unsigned application without rewriting it.
if [ -z "${APP_PATH:-}" ]; then
  products="$BUILD_ROOT/derived/Build/Products/Release-iphoneos"
  shopt -s nullglob
  apps=("$products"/*.app)
  test "${#apps[@]}" -eq 1
  APP_PATH="${apps[0]}"
fi
test -d "$APP_PATH"
test -f "$APP_PATH/Info.plist"
  # Inspect the original output, never mutate it.
  /usr/bin/plutil -p "$APP_PATH/Info.plist" > "$EVIDENCE/generated-info-plist.txt"
  expected=$(nix eval --raw --file ci/official-policy.nix settings.MAC_OS_X_PRODUCT_BUILD_VERSION)
  actual=$(/usr/libexec/PlistBuddy -c 'Print BuildMachineOSBuild' "$APP_PATH/Info.plist")
  printf 'expected=%s\nactual=%s\n' "$expected" "$actual" | tee "$EVIDENCE/metadata-check.txt"
  test "$actual" = "$expected"
executable=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$APP_PATH/Info.plist")
test -f "$APP_PATH/$executable"
test ! -e "$APP_PATH/embedded.mobileprovision"
test ! -d "$APP_PATH/_CodeSignature"
xcrun lipo -archs "$APP_PATH/$executable" | grep -x arm64
if [ "$REFERENCE" = people-in-space ]; then
  xcrun otool -l "$APP_PATH/$executable" > "$EVIDENCE/intermediates/final-load-commands.txt"
  xcrun otool -Iv "$APP_PATH/$executable" > "$EVIDENCE/intermediates/final-indirect-symbols.txt"
fi
# The same GNU tar policy as the small fixtures and reprotest.
gnutar=$(nix build --no-link --print-out-paths "$NIXPKGS#gnutar")
PATH="$gnutar/bin:$PATH" bash "$GITHUB_WORKSPACE/scripts/package-canonical-app.sh" "$APP_PATH" "$EVIDENCE/payload.tar"
"$gnutar/bin/tar" --numeric-owner -tvf "$EVIDENCE/payload.tar" > "$EVIDENCE/payload-list.txt"
