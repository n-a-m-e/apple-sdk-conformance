#!/usr/bin/env bash
# Original workflow commands; preserve independent step environment and exit status.
set -e
case "${1:?adapter step required}" in
release)
set -euo pipefail
definition=$(nix eval --json --file ci/release-sdk-sources.nix "$ADAPTER")
repo=$(jq -er .repo <<< "$definition")
tag=$(jq -er .tag <<< "$definition")
digest=$(jq -er .sha256 <<< "$definition")
bash scripts/resolve-release-sdk.sh "$ADAPTER" "$EVIDENCE/release-asset.json"
cp "$EVIDENCE/release-asset.json.release.json" "$ROOT/release.json"
sysroot=$(jq -er .original "$EVIDENCE/release-asset.json.sdk.json")
test -d "$sysroot"
echo "SYSROOT=$sysroot" >> "$GITHUB_ENV"
printf '%s\n' "$repo $tag" "$digest" > "$EVIDENCE/release.txt"
;;
graphics-zig)
set -euo pipefail
zig=$(nix build --no-link --print-out-paths "$NIXPKGS#zig")
echo "$zig/bin" >> "$GITHUB_PATH"
echo "$zig" > "$EVIDENCE/zig-package.txt"
if [ "$ADAPTER" = graphics ]; then
  bundled="$SOURCE/cmd/gd/internal/builder/bundled"
  mkdir "$ROOT/sysroot"
  cp -R "$bundled/macos/." "$ROOT/sysroot/"
  cp -R "$bundled/ios/." "$ROOT/sysroot/"
  header=$(find -L "$zig" -path '*/any-darwin-any/sys/types.h' -print -quit)
  test -n "$header"
  echo "DARWIN_INCLUDE=$(dirname "$(dirname "$header")")" >> "$GITHUB_ENV"
  # Adapt the upstream flat overlay to the usual Darwin sysroot layout.
  # Symlinks refer only to original SDK contents.
  mkdir -p "$ROOT/sysroot/usr" "$ROOT/sysroot/System/Library"
  ln -s ../lib "$ROOT/sysroot/usr/lib"
  ln -s ../../Frameworks "$ROOT/sysroot/System/Library/Frameworks"
  echo "SYSROOT=$ROOT/sysroot" >> "$GITHUB_ENV"
fi
;;
generated)
set -euo pipefail
cd "$SOURCE"
nix shell --impure --expr 'let pkgs = import (builtins.getFlake (builtins.getEnv "NIXPKGS")) { system = "x86_64-linux"; }; in pkgs.python3.withPackages (p: [ p.httpx p.h2 ])' -c python3 -m tools.apple_sdk_gen --sdk-version 26.2 --platforms ios --include-simulators --frameworks Foundation,UIKit,CoreFoundation,CoreGraphics,QuartzCore --include-libc --output "$ROOT/generated"
platform=iPhoneOS
if [[ "$TARGET" == *simulator ]]; then platform=iPhoneSimulator; fi
sysroot="$ROOT/generated/Xcode.app/Contents/Developer/Platforms/$platform.platform/Developer/SDKs/$platform.sdk"
test -d "$sysroot"
echo "SYSROOT=$sysroot" >> "$GITHUB_ENV"
;;
padmint)
set -euo pipefail
cd "$SOURCE"
python3 - "$ROOT/sysroot" < "$GITHUB_WORKSPACE/scripts/assemble-padmint-sdk.py"
echo "SYSROOT=$ROOT/sysroot" >> "$GITHUB_ENV"
;;
omarchy)
set -euo pipefail
nix flake prefetch --json "$(jq -er .objc4 "$EVIDENCE/candidate.json")" > "$EVIDENCE/objc4-source.json"
objc=$(jq -er .storePath "$EVIDENCE/objc4-source.json")
sysroot="$ROOT/headers"
mkdir -p "$sysroot/usr/include/objc"
for h in objc.h objc-api.h NSObject.h NSObjCRuntime.h runtime.h message.h Protocol.h; do cp "$objc/runtime/$h" "$sysroot/usr/include/objc/"; done
cp "$SOURCE/sdk-free/headers/." "$sysroot/" -R
chmod -R u+w "$sysroot"
echo "SYSROOT=$sysroot" >> "$GITHUB_ENV"
;;
header-controls)
set -euo pipefail
if [ "$ADAPTER" = gamepack-headers ]; then
  echo "SYSROOT=$SOURCE/tools/winbuild/darwin-stubs/include" >> "$GITHUB_ENV"
else
  cd "$ROOT"
  fixture="$SOURCE/decompiler/crates/kuna-analysis/tests/fixtures"
  sed -n '/^mkdir -p sdk\/usr\/include\/objc$/,/^D="docker run/p' "$fixture/README.md" | sed '$d' > upstream-sdk-recipe.sh
  test -s upstream-sdk-recipe.sh
  bash upstream-sdk-recipe.sh
  test -s sdk/usr/include/objc/NSObject.h
  echo "SYSROOT=$ROOT/sdk" >> "$GITHUB_ENV"
fi
;;
*) echo "Unknown adapter step: $1" >&2; exit 2;;
esac
