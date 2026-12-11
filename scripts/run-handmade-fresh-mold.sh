#!/usr/bin/env bash
# Fresh original source on each host; no archived object or executable enters linking.
source scripts/handmade-toolchain-common.sh
source scripts/evidence-common.sh
linker="$1"
out="$PWD/evidence/handmade/$lane"; mkdir -p "$out"
printf '%s\n' "$profile" > "$out/profile.json"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
uname -a > "$out/host.txt"
unset RC_UUID_SALT
# Existing packaged inspector, not an LLVM linker experiment.
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
if [ "$(uname -s)" = Darwin ]; then
  sdkname=iphoneos; if [ "$lane" = simulator ]; then sdkname=iphonesimulator; fi
  nix eval --json --file xcode-policy.nix toolchain > "$out/xcode-policy.json"
  bash scripts/select-official-xcode.sh "$out/xcode-policy.json" "$sdkname" strict
  root=$(xcrun --sdk "$sdkname" --show-sdk-path)
  test "$(xcrun --sdk "$sdkname" --show-sdk-version)" = "$sdkversion"
  xcodebuild -version > "$out/xcode.txt"
  xcrun --sdk "$sdkname" --show-sdk-build-version > "$out/sdk-build.txt"
  cc=$(xcrun --sdk "$sdkname" --find clang)
  compileRoot="$root"; compileExtra=(); modes=(default)
else
  bash scripts/resolve-prepared-sdk.sh minidarwin "$arch" "$out/release.json"
  compileRoot=$(jq -er .original "$out/release.json.sdk.json")
  root=$(jq -er .retargeted "$out/release.json.sdk.json")
  nix hash path "$compileRoot" > "$out/original-sdk.hash"
  nix hash path "$root" > "$out/retargeted-sdk.hash"
  cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.clang-unwrapped")/bin/clang"
  compileExtra=("${metadata[@]}")
  modes=(default aligned)
  # For the aligned diagnostic only, derive stub version from the archived
  # native metadata, never use a native SDK file, object or executable.
  if [ "$lane" = device ]; then run=48716363287; commit=e4a39ff4357ff0f42170c16a48039286d310b676
  else run=48721438227; commit=c50754f56c96204e2009382d92775f5418e29540; fi
  download_pinned_artifact "$run" "$commit" name "modern-native-$REPLICA" "reference-metadata/$lane"
  (cd "reference-metadata/$lane/default" && sha256sum -c SHA256SUMS)
  macho="reference-metadata/$lane/default/macho.txt"
  current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "$macho")
  compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "$macho")
  test -n "$current" && test -n "$compat"
  stub=""
  for f in "$root/usr/lib/libSystem.tbd" "$root/usr/lib/libSystem.B.tbd" "$root/lib/libSystem.tbd"; do
    if [ -f "$f" ] && grep -q 'tbd-version:' "$f"; then stub="$f"; break; fi
  done
  test -n "$stub"
  mkdir -p "$out/library"; cp -L "$stub" "$out/original.tbd"
  python3 scripts/align-libsystem-version.py "$out/original.tbd" "$out/library/libSystem.tbd" "$current" "$compat"
  (cd "$out" && sha256sum original.tbd library/libSystem.tbd > stub.sha256)
fi
"$cc" --version > "$out/compiler.txt"
cmd=("$cc" -target "$TARGET" -isysroot "$compileRoot" "${flags[@]}" ${compileExtra[@]+"${compileExtra[@]}"} -c "$app/main.c" -o "$out/main.o")
printf '%q ' "${cmd[@]}" > "$out/compile-command.txt"
"${cmd[@]}" > "$out/compile.log" 2>&1 || { cat "$out/compile.log"; exit 1; }
(cd "$out" && sha256sum main.o > object.sha256)
for mode in "${modes[@]}"; do
  d="$out/$mode"; mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  extra=(); if [ "$mode" = aligned ]; then extra=(-L "$out/library"); fi
  cmd=("$linker" -arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -no_adhoc_codesign -fixup_chains -syslibroot "$root" ${extra[@]+"${extra[@]}"} "$out/main.o" -lSystem -o "$d/handmade-ios.app/handmade-ios")
  printf '%q ' "${cmd[@]}" > "$d/link-command.txt"
  rc=0; "${cmd[@]}" > "$d/link.log" 2>&1 || rc=$?
  echo "$rc" > "$d/link.exit"
  if [ "$rc" = 0 ]; then package "$d"; diagnose "$d"
  else cat "$d/link.log"; fi
done
