#!/usr/bin/env bash
# Link original upstream fixture; never modify any resulting Mach-O.
set -euo pipefail
mkdir -p evidence products
(cd fixture && shasum -a 256 -c SHA256SUMS)
cp fixture/SHA256SUMS evidence/inputs.sha256
case "$VARIANT" in
  apple)
    nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
    bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphonesimulator strict
    linker=$(xcrun --find ld)
    xcodebuild -version > evidence/xcode.txt
    "$linker" -version_details > evidence/linker.txt 2>&1 || "$linker" -v > evidence/linker.txt 2>&1
    ;;
  llvm22)
    nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
    linker=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.lld")/bin/ld64.lld
    "$linker" --version > evidence/linker.txt
    ;;
  llvm22-layout)
    linker="${SHARED_LLVM_PATH:?}/bin/ld64.lld"
    source scripts/modern-layout-environment.sh
    "$linker" --version > evidence/linker.txt
    env | LC_ALL=C sort | grep '^CG_' > evidence/layout-switches.txt
    ;;
  *) exit 2;;
esac
shasum -a 256 "$linker" > evidence/linker.sha256
uname -a > evidence/host.txt
common=(-arch x86_64 -platform_version macos 13.0 13.0 -syslibroot "$PWD/fixture/sdk" -lSystem -e _main -no_adhoc_codesign "$PWD/fixture/test.o")
# Mirror the upstream UUID variants with explicit, identical options on each linker.
for name in a b c d; do
  options=()
  case "$name" in c) options=(-final_output products/a);; d) options=(-no_uuid);; esac
  "$linker" "${common[@]}" "${options[@]}" -o "products/$name"
  cp "products/$name" "evidence/$name"
done
(cd evidence && shasum -a 256 a b c d > SHA256SUMS)
