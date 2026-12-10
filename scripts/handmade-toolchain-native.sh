#!/usr/bin/env bash
source scripts/handmade-toolchain-common.sh
mkdir -p native
printf '%s\n' "$profile" > native/profile.json
printf '%s\n' "$sourcehash" > native/source-hash.txt
sudo xcode-select -s "$(nix eval --raw --file xcode-policy.nix toolchain.xcodePath)"
xcodebuild -version > native/xcode.txt
grep -Fx "Xcode $(nix eval --raw --file xcode-policy.nix toolchain.xcodeVersion)" native/xcode.txt
grep -Fx "Build version $(nix eval --raw --file xcode-policy.nix toolchain.xcodeBuild)" native/xcode.txt
sdkname=iphoneos; if [ "$lane" = simulator ]; then sdkname=iphonesimulator; fi
sdk=$(xcrun --sdk "$sdkname" --show-sdk-path)
test "$(xcrun --sdk "$sdkname" --show-sdk-version)" = "$sdkversion"
printf '%s\n' "$sdkname" "$sdkversion" "$(xcrun --sdk "$sdkname" --show-sdk-build-version)" > native/sdk.txt
cc=$(xcrun --sdk "$sdkname" --find clang)
"$cc" --version > native/compiler.txt
xcrun ld -v > native/linker.txt 2>&1 || true
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
"$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" -c "$app/main.c" -o native/main.o
(cd native && sha256sum main.o > object.sha256)
printf 'route\tstatus\thash\n' > native/report.tsv
for route in default classic modern prime open-ld64; do
  d="native/$route"; mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  extra=()
  case "$route" in
    classic) extra=(-Wl,-ld_classic);;
    modern) extra=(-Wl,-ld_new);;
    prime) extra=(-Wl,-ld_prime);;
    open-ld64)
      # Official public ld64 source packaged by Nixpkgs; Mac only.
      if p=$(nix build --no-link --print-out-paths "$nixpkgs#ld64" 2>"$d/setup.log"); then
        extra=(--ld-path="$p/bin/ld")
        "$p/bin/ld" -v > "$d/linker.txt" 2>&1 || true
      else printf '%s\tsetup-failed\t-\n' "$route" >> native/report.tsv; continue; fi;;
  esac
  "$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" "${unsigned[@]}" "${extra[@]}" -### "$app/main.c" -o "$d/handmade-ios.app/handmade-ios" > "$d/driver.txt" 2>&1 || true
  if "$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" "${unsigned[@]}" "${extra[@]}" "$app/main.c" -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 && package "$d"; then
    diagnose "$d"
    printf '%s\tsuccess\t%s\n' "$route" "$(sha256sum "$d/payload.tar" | cut -d' ' -f1)" >> native/report.tsv
  else printf '%s\tfailed\t-\n' "$route" >> native/report.tsv; fi
done
cat native/report.tsv | tee -a "$GITHUB_STEP_SUMMARY"
test -f native/default/payload.tar
