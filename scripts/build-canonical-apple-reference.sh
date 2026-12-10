#!/usr/bin/env bash
# Exact original canonical Apple reference build procedure, now shared through the reusable native executor.
set -euo pipefail
umask 022
out="$RUNNER_TEMP/apple-reference"
mkdir -p "$out"
nix eval --json --file minimal-build-profiles.nix handmade > "$out/profile.json"
nix eval --json --file minimal-references.nix refs.handmade-c > "$out/reference.json"
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
printf '%s\n' "$nixpkgs" > "$out/nixpkgs.txt"
{ uname -a; echo "image=${ImageOS:-unknown}/${ImageVersion:-unknown}"; } > "$out/host.txt"
printf '%s\n' "$TARGET" > "$out/target.txt"
test "$TARGET" = "$(jq -er ".targets.$LANE" "$out/profile.json")"
for pkg in coreutils gnutar $(jq -er '.llvm.llvm' "$out/profile.json"); do
  p=$(nix build --no-link --print-out-paths "$nixpkgs#$pkg")
  export PATH="$p/bin:$PATH"
done
clang=$(nix build --no-link --print-out-paths "$nixpkgs#$(jq -er .llvm.clang "$out/profile.json")")/bin/clang
lld=$(nix build --no-link --print-out-paths "$nixpkgs#$(jq -er .llvm.lld "$out/profile.json")")/bin/ld64.lld
sdkname=iphoneos; if [ "$LANE" = simulator ]; then sdkname=iphonesimulator; fi
nix eval --json --file xcode-policy.nix toolchain > "$out/xcode-policy.json"
bash scripts/select-official-xcode.sh "$out/xcode-policy.json" "$sdkname" strict
xcodebuild -version > "$out/xcode.txt"
sdk=$(xcrun --sdk "$sdkname" --show-sdk-path)
version=$(xcrun --sdk "$sdkname" --show-sdk-version)
test "$version" = "$(jq -er .sdkVersion "$out/profile.json")"
printf '%s\n' "$sdkname" "$version" "$(xcrun --sdk "$sdkname" --show-sdk-build-version)" > "$out/sdk.txt"
nix flake prefetch --json "$(jq -er .source "$out/reference.json")" > "$out/source.json"
jq -er .hash "$out/source.json" > "$out/source-hash.txt"
src=$(jq -er .storePath "$out/source.json")
profile=()
while IFS= read -r flag; do profile+=("$flag"); done < <(jq -r '.flags[]' "$out/profile.json")
unsigned=()
while IFS= read -r flag; do unsigned+=("$flag"); done < <(jq -r '.unsignedFlags[]' "$out/profile.json")
open_link=()
while IFS= read -r flag; do open_link+=("$flag"); done < <(jq -r '.openLinkFlags[]' "$out/profile.json")
tar_flags=()
while IFS= read -r flag; do tar_flags+=("$flag"); done < <(jq -r '.tarFlags[]' "$out/profile.json")
status=0
for route in open-llvm native-xcode; do
  d="$out/$route"
  mkdir -p "$d"
  # Separate clean outputs; no forced SDK metadata on Apple references.
  set +e
  (
    set -e
    cc="$clang"
    link=("${open_link[@]}" --ld-path="$lld" -F "$sdk/System/Library/Frameworks" -L "$sdk/usr/lib/swift")
    if [ "$route" = native-xcode ]; then
      cc=$(xcrun --sdk "$sdkname" --find clang)
      link=()
    fi
    "$cc" --version > "$d/compiler.txt"
    if [ "$route" = open-llvm ]; then "$lld" --version >> "$d/compiler.txt"; else xcrun ld -v >> "$d/compiler.txt" 2>&1 || true; fi
    bundle="$d/handmade-ios.app"
    mkdir "$bundle"
    cp "$src/handmade-ios.app/Info.plist" "$bundle/"
    chmod 644 "$bundle/Info.plist"
    common=(-target "$TARGET" -isysroot "$sdk" "${profile[@]}")
    "$cc" "${common[@]}" -c "$src/main.c" -o "$d/main.o"
    if [ "$route" = native-xcode ]; then
      "$cc" "${common[@]}" "${unsigned[@]}" "$src/main.c" -o "$bundle/handmade-ios"
    else
      "$cc" "${common[@]}" "${unsigned[@]}" "${link[@]}" "$src/main.c" -o "$bundle/handmade-ios"
    fi
    chmod 755 "$bundle/handmade-ios"
    llvm-objdump --macho --private-headers "$bundle/handmade-ios" > "$d/macho.txt"
    grep -q MH_EXECUTE "$d/macho.txt" || grep -Eiq '[[:space:]]EXECUTE[[:space:]]' "$d/macho.txt"
    if grep -q LC_CODE_SIGNATURE "$d/macho.txt"; then exit 1; fi
    if [ "$LANE" = simulator ]; then grep -Ei 'IOSSIMULATOR|iOS Simulator|platform[[:space:]]+7' "$d/macho.txt"; else grep -Ei 'platform[[:space:]]+(IOS|2)([[:space:]]|$)' "$d/macho.txt"; fi
    (cd "$bundle" && sha256sum handmade-ios Info.plist) > "$d/files.sha256"
    tar "${tar_flags[@]}" -cf "$d/payload.tar" -C "$d" handmade-ios.app
    (cd "$d" && sha256sum payload.tar > SHA256SUMS)
    cat "$d/SHA256SUMS"
  ) > "$d/build.log" 2>&1
  rc=$?
  set -e
  echo "$rc" > "$d/build.exit"
  cat "$d/build.log"
  if [ "$rc" != 0 ]; then status=1; fi
done
exit "$status"
