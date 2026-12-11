#!/usr/bin/env bash
# Native compact unwind structure holdouts; no SDK exports.
set -euo pipefail
mkdir -p evidence
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
ld=$(xcrun --find ld)
"$ld" -version_details > evidence/linker.txt 2>&1 || "$ld" -v > evidence/linker.txt 2>&1
unset RC_UUID_SALT
for lane in arm64-ios x86_64-ios-simulator; do
  case "$lane" in
    arm64-ios) arch=arm64; sdk=iphoneos; platform=ios; target=arm64-apple-ios17.0;;
    x86_64-ios-simulator) arch=x86_64; sdk=iphonesimulator; platform=ios-simulator; target=x86_64-apple-ios17.0-simulator;;
  esac
  root=$(xcrun --sdk "$sdk" --show-sdk-path)
  version=$(xcrun --sdk "$sdk" --show-sdk-version)
  cc=$(xcrun --sdk "$sdk" --find clang)
  for mode in single multiple mixed; do
    d="$PWD/evidence/$lane/$mode"; mkdir -p "$d"
    case "$mode" in
      single) printf 'int main(void) { volatile int x=37; return x; }\n' > "$d/fixture.c";;
      multiple) printf '__attribute__((noinline)) int helper(int x) { volatile int y=x+7; return y; }\nint main(void) { return helper(30); }\n' > "$d/fixture.c";;
      mixed) printf '__attribute__((noinline)) int leaf(int x) { return x+1; }\n__attribute__((noinline)) int framed(int x) { volatile int y[64]; y[0]=x; return leaf(y[0]); }\nint main(void) { return framed(36); }\n' > "$d/fixture.c";;
    esac
    flags=(-O0 -fno-omit-frame-pointer)
    if [ "$mode" = mixed ]; then flags=(-O2 -fomit-frame-pointer -fno-optimize-sibling-calls); fi
    "$cc" -target "$target" -isysroot "$root" "${flags[@]}" -g0 -funwind-tables -c "$d/fixture.c" -o "$d/main.o"
    (cd "$d" && shasum -a 256 fixture.c main.o > inputs.sha256)
    "$ld" -arch "$arch" -platform_version "$platform" 17.0 "$version" -syslibroot "$root" -lSystem -e _main -no_adhoc_codesign "$d/main.o" -o "$d/fixture"
    (cd "$d" && shasum -a 256 fixture > SHA256SUMS)
  done
done
