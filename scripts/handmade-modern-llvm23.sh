#!/usr/bin/env bash
# Focused fresh source experiment. Keep honest linker identity and original outputs.
source scripts/handmade-toolchain-common.sh
out=evidence
mkdir -p "$out"
printf '%s\n' "$profile" > "$out/profile.json"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
{ uname -a; echo "image=${ImageOS:-unknown}/${ImageVersion:-unknown}"; } > "$out/host.txt"
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
if [ "$MODE" = native ]; then
  sudo xcode-select -s "$(nix eval --raw --file xcode-policy.nix toolchain.xcodePath)"
  xcodebuild -version > "$out/xcode.txt"
  grep -Fx "Xcode $(nix eval --raw --file xcode-policy.nix toolchain.xcodeVersion)" "$out/xcode.txt"
  grep -Fx "Build version $(nix eval --raw --file xcode-policy.nix toolchain.xcodeBuild)" "$out/xcode.txt"
  sdkname=iphoneos; if [ "$lane" = simulator ]; then sdkname=iphonesimulator; fi
  sdk=$(xcrun --sdk "$sdkname" --show-sdk-path)
  test "$(xcrun --sdk "$sdkname" --show-sdk-version)" = "$sdkversion"
  xcrun --sdk "$sdkname" --show-sdk-build-version > "$out/sdk-build.txt"
  cc=$(xcrun --sdk "$sdkname" --find clang)
  "$cc" --version > "$out/compiler.txt"
  xcrun ld -v > "$out/linker.txt" 2>&1 || true
  test -s "$out/linker.txt"
  "$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" -c "$app/main.c" -o "$out/main.o"
  (cd "$out" && sha256sum main.o > object.sha256)
  d="$out/default"; mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  # Same native driver invocation as the historical strict reference.
  "$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" "${unsigned[@]}" "$app/main.c" -o "$d/handmade-ios.app/handmade-ios"
  package "$d"; diagnose "$d"
  # Vary exactly one dimension of the output path or UUID option per probe.
  printf 'probe\tstatus\n' > "$out/probes.tsv"
  for variant in same-path repeat-path other-directory other-leaf no-uuid random-uuid headerpad-large; do
    p="$out/probes/$variant"; mkdir -p "$p"
    dest="$out/probes/same-path/handmade-ios"; extra=()
    case "$variant" in
      other-directory) dest="$p/handmade-ios";;
      other-leaf) dest="$out/probes/same-path/handmade-other";;
      no-uuid) dest="$p/handmade-ios"; extra=(-Wl,-no_uuid);;
      random-uuid) dest="$p/handmade-ios"; extra=(-Wl,-random_uuid);;
      headerpad-large) dest="$p/handmade-ios"; extra=(-Wl,-headerpad,5000);;
    esac
    if "$cc" -target "$TARGET" -isysroot "$sdk" "${unsigned[@]}" "${extra[@]}" "$out/main.o" -o "$dest" > "$p/link.log" 2>&1; then
      cp "$dest" "$p/output"
      printf '%s\tsuccess\n' "$variant" >> "$out/probes.tsv"
    else
      printf '%s\tfailed\n' "$variant" >> "$out/probes.tsv"
      cat "$p/link.log"
    fi
  done
  cat "$out/probes.tsv"
else
  # The native output is evidence, not an SDK or an object used for linking.
  (cd native/default && sha256sum -c SHA256SUMS)
  sha256sum native/default/payload.tar | cut -d' ' -f1 > "$out/reference.sha256"
  test "$sourcehash" = "$(cat native/source-hash.txt)"
  cmp "$out/profile.json" native/profile.json
  tag=$(nix eval --raw --file sdks.nix candidates.minidarwin.release)
  repo=$(nix eval --raw --file sdks.nix candidates.minidarwin.releaseRepository)
  name=$(nix eval --raw --file sdks.nix candidates.minidarwin.releaseAssets.arm64.name)
  digest=$(nix eval --raw --file sdks.nix candidates.minidarwin.releaseAssets.arm64.sha256)
  gh api "repos/$repo/releases/tags/$tag" | jq -e --arg n "$name" --arg h "sha256:$digest" '[.assets[]|select(.name==$n and .digest==$h)]|if length==1 then .[0]|{id,name,digest,size,browser_download_url} else error("pinned asset missing") end' > "$out/release.json"
  curl -fL --retry 3 "$(jq -er .browser_download_url "$out/release.json")" -o "$RUNNER_TEMP/$name"
  echo "$digest  $RUNNER_TEMP/$name" | sha256sum -c -
  mkdir "$RUNNER_TEMP/sdk"
  case "$name" in *.zip) unzip -q "$RUNNER_TEMP/$name" -d "$RUNNER_TEMP/sdk";; *) tar -xf "$RUNNER_TEMP/$name" -C "$RUNNER_TEMP/sdk";; esac
  header=$(find "$RUNNER_TEMP/sdk" -path '*/usr/include/unistd.h' -print -quit); test -n "$header"
  root="${header%/usr/include/unistd.h}"
  nix hash path "$root" > "$out/original-sdk.hash"
  cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_23.clang-unwrapped")/bin/clang"
  "$cc" --version > "$out/compiler.txt"
  "$cc" -target "$TARGET" -isysroot "$root" "${flags[@]}" "${metadata[@]}" -c "$app/main.c" -o "$out/main.o" > "$out/compile.log" 2>&1 || { cat "$out/compile.log"; exit 1; }
  (cd "$out" && sha256sum main.o > object.sha256)
  echo "Fresh object versus native: $(same "$out/main.o" native/main.o)"
  cp -a "$root" "$RUNNER_TEMP/retargeted-sdk"
  root="$RUNNER_TEMP/retargeted-sdk"
  chmod -R u+w "$root"
  find "$root/usr/lib" -type f -name '*.tbd' -print0 | while IFS= read -r -d '' f; do
    sed -E '/targets:|platform:/ {s/x86_64-macos/x86_64-ios-simulator/g; s/arm64-macos/arm64-ios/g; s/platform:[[:space:]]*macosx?$/platform: ios/;}' "$f" > "$f.tmp"
    mv "$f.tmp" "$f"
  done
  nix hash path "$root" > "$out/retargeted-sdk.hash"
  mkdir -p "$out/library"
  stub="$root/usr/lib/libSystem.tbd"
  if ! grep -q 'tbd-version:' "$stub"; then stub="$root/usr/lib/libSystem.B.tbd"; fi
  cp -L "$stub" "$out/original-retargeted.tbd"
  current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' native/default/macho.txt)
  compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' native/default/macho.txt)
  python3 scripts/align-libsystem-version.py "$out/original-retargeted.tbd" "$out/library/libSystem.tbd" "$current" "$compat"
  (cd "$out" && sha256sum main.o original-retargeted.tbd library/libSystem.tbd original-sdk.hash retargeted-sdk.hash > inputs.sha256)
  linker="$(nix build --impure --file handmade-modern-binder.nix --argstr version 23 --no-link --print-out-paths -L)/bin/ld64.lld"
  "$linker" --version > "$out/linker.txt"
  sha256sum "$linker" | cut -d' ' -f1 > "$out/linker.sha256"
  export CG_COMPACT_LAST_UNWIND=8 CG_PAGE_LINKEDIT=1 CG_STUBS_FIRST=1 CG_MODERN_COMMAND_ORDER=1 CG_SOURCE_VERSION=1 CG_LOCAL_SINGLETON_ENCODINGS=1 CG_ALIGN_UNWIND_PAGE=1 CG_SORT_SYMBOL_STRINGS=1 CG_CHAINED_EMPTY_STRING=1 CG_POSTORDER_TRIE=1 CG_BIND_ONLY_OFFSET_POINTERS=1 CG_MODERN_DYLIB_TIMESTAMP=1
  env | grep '^CG_' | sort > "$out/experimental-switches.txt"
  d="$out/default"; mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  "$cc" -target "$TARGET" --ld-path="$linker" -nostdlib -isysroot "$root" "${unsigned[@]}" "-Wl,-platform_version,$platform,$deployment,$sdkversion" -L "$out/library" "$out/main.o" -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 || { cat "$d/link.log"; exit 1; }
  package "$d"; diagnose "$d"
  echo "Fresh payload versus native: $(same "$d/payload.tar" native/default/payload.tar)"
fi
