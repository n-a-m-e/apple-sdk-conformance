#!/usr/bin/env bash
source scripts/handmade-toolchain-common.sh
out=clean; mkdir -p "$out/handmade-ios.app"
test "$sourcehash" = "$(cat native/source-hash.txt)"
(cd native/default && sha256sum -c SHA256SUMS)
cp native/default/payload.tar "$out/native-payload.tar"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
source scripts/handmade-toolchain-setup.sh
# Compare tool version, not host-dependent installation paths.
head -n 1 "$out/compiler.txt" > "$out/compiler-version.txt"
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' native/default/macho.txt)
compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' native/default/macho.txt)
mkdir -p "$out/library"
if [ "$SDK" = tinygo-macos ]; then
  nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.tinygo-macos.source)" > "$out/sdk-source.json"
  src=$(jq -er .storePath "$out/sdk-source.json")
  jq -er .hash "$out/sdk-source.json" > "$out/sdk-hash.txt"
  headers="$src/src/usr/include"
  "$cc" -target "$TARGET" --ld-path="$linker" -nostdlib -dynamiclib "${unsigned[@]}" -Wl,-install_name,/usr/lib/libSystem.B.dylib "-Wl,-compatibility_version,$compat" "-Wl,-current_version,$current" "$src/src/x86_64/libSystem.s" -o "$out/library/libSystem.dylib"
else
  test "$SDK" = isim && test "$lane" = simulator
  version=$(nix eval --raw --file sdks.nix candidates.isim.release)
  digest=$(nix eval --raw --file sdks.nix candidates.isim.releaseSha256)
  name="isim-$version-linux-x86_64.tar.gz"
  url=$(gh api "repos/kolabs-dev/isim/releases/tags/v$version" | jq -er --arg n "$name" --arg d "sha256:$digest" '.assets[]|select(.name==$n and .digest==$d)|.browser_download_url')
  curl -fL --retry 3 "$url" -o "$RUNNER_TEMP/$name"
  echo "$digest  $RUNNER_TEMP/$name" | sha256sum -c -
  tar -xf "$RUNNER_TEMP/$name" -C "$RUNNER_TEMP"
  src="$RUNNER_TEMP/isim-$version-linux-x86_64/sdk"
  nix hash path "$src" > "$out/sdk-hash.txt"
  headers="$src/usr/include"
  python3 scripts/align-libsystem-version.py "$src/usr/lib/libSystem.tbd" "$out/library/libSystem.tbd" "$current" "$compat"
fi
nix hash path "$out/library" > "$out/input-hash.txt"
"$cc" -target "$TARGET" -nostdlibinc -isystem "$headers" "${flags[@]}" "${metadata[@]}" -c "$app/main.c" -o "$out/main.o"
extra=()
case "$VARIANT" in
  default) ;;
  no-encryption) extra=(-Wl,-no_encryption);;
  chained) extra=(-Wl,-fixup_chains);;
  chained-no-encryption) extra=(-Wl,-fixup_chains -Wl,-no_encryption);;
  *) exit 1;;
esac
cp "$app/handmade-ios.app/Info.plist" "$out/handmade-ios.app/"
"$cc" -target "$TARGET" --ld-path="$linker" -nostdlib "${unsigned[@]}" "-Wl,-platform_version,$platform,$deployment,$sdkversion" "${extra[@]}" -L "$out/library" "$out/main.o" -lSystem -o "$out/handmade-ios.app/handmade-ios"
package "$out"
diagnose "$out"
cmp "$out/main.o" native/main.o
cmp "$out/payload.tar" "$out/native-payload.tar"
