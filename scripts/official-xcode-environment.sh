#!/usr/bin/env bash
# Original Select official Xcode and record build environment implementation; environment supplied by caller.
mode=strict
if [ "$PROFILE" = baseline ]; then
  mode=baseline
  jq -n --arg path "$XCODE_PATH" '{xcodePath:$path}' > "$BUILD_ROOT/toolchain.json"
fi
bash scripts/select-official-xcode.sh "$BUILD_ROOT/toolchain.json" iphoneos "$mode"
{
  echo "reference=$REFERENCE"
  cat "$EVIDENCE/source-identity.txt"
  echo "image=${ImageOS:-unknown}/${ImageVersion:-unknown}"
  uname -m
  sw_vers
  xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-version
  xcrun --sdk iphoneos --show-sdk-build-version
} > "$EVIDENCE/environment.txt"
cat "$EVIDENCE/environment.txt"
if [ "$PROFILE" != baseline ]; then
  {
    xcodebuild -version
    xcrun --sdk iphoneos --show-sdk-version
    xcrun --sdk iphoneos --show-sdk-build-version
    uname -m
    cat "$EVIDENCE/source-identity.txt"
  } >> "$EVIDENCE/declared-inputs.txt"
  # Pin external command-line tools, while leaving Apple's own tools untouched.
  for pkg in $(nix eval --json --file ci/official-policy.nix utilities | jq -r '.[]'); do
    path=$(nix build --no-link --print-out-paths "$NIXPKGS#$pkg")
    echo "$path/bin" >> "$GITHUB_PATH"
    echo "$pkg=$path" >> "$EVIDENCE/declared-inputs.txt"
  done
  {
    echo "Actual host information (not overridden in provenance):"
    sw_vers
    uname -m
    printf 'HOME=%s\nPATH=%s\n' "$HOME" "$PATH"
    for tool in /usr/bin/ditto /usr/bin/plutil /usr/bin/codesign /usr/bin/touch /usr/bin/find; do
      shasum -a 256 "$tool"
    done
  } > "$EVIDENCE/host-tools.txt"
fi
