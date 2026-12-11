#!/usr/bin/env bash
# Native linker controls: same tiny return-only semantic fixture, four targets.
# No Apple SDK material is uploaded. Output bytes and provenance only.
set -euo pipefail
mkdir -p evidence
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
xcodebuild -version > evidence/xcode.txt
linker=$(xcrun --find ld)
"$linker" -version_details > evidence/linker.txt 2>&1 || "$linker" -v > evidence/linker.txt 2>&1
printf '.text\n.globl _main\n_main:\n ret\n' > evidence/fixture.s
fixtures=(plain)
modes=(default pad10000 pad20000)
if [ "${PADDING_SWEEP:-0}" = 1 ]; then
  fixtures=(plain aligned)
  modes=(default pad0 pad10 pad40 pad80 no-uuid)
  printf '.text\n.p2align 4\n.globl _main\n_main:\n ret\n.section __TEXT,__cstring,cstring_literals\n.asciz "layout control"\n' > evidence/aligned.s
fi
if [ "${UUID_DOMAIN_SWEEP:-0}" = 1 ]; then
  test "${PADDING_SWEEP:-0}" = 0
  fixtures=(plain filled)
  modes=(default pad10000)
  # Nonzero read-only section data, not executable instructions. This
  # separates large file size from a large empty header reservation.
  printf '.text\n.globl _main\n_main:\n ret\n.section __TEXT,__const\n.space 65536, 0x5a\n' > evidence/filled.s
fi
rows=(arm64:iphoneos:ios:17.0 arm64:iphonesimulator:ios-simulator:17.0 x86_64:iphonesimulator:ios-simulator:17.0 arm64:macosx:macos:13.0 x86_64:macosx:macos:13.0)
if [ "${UUID_BOUNDARY_SWEEP:-0}" = 1 ]; then
  test "${PADDING_SWEEP:-0}" = 0
  test "${UUID_DOMAIN_SWEEP:-0}" = 0
  # Distinct nonzero payload sizes around 16/32/64KiB boundaries.
  rows=(arm64:iphoneos:ios:17.0 arm64:iphonesimulator:ios-simulator:17.0 x86_64:iphonesimulator:ios-simulator:17.0)
  fixtures=(size0 size4096 size8192 size12288 size16384 size20480 size28672 size32768 size49152 size65536)
  if [ "${UUID_LARGE_BOUNDARY:-0}" = 1 ]; then
    fixtures=(size196608 size229376 size245760 size262144 size278528 size491520 size524288 size1048576)
  fi
  modes=(default)
  for kind in "${fixtures[@]}"; do
    printf '.text\n.globl _main\n_main:\n ret\n.section __TEXT,__const\n.space %s, 0x5a\n' "${kind#size}" > "evidence/$kind.s"
  done
fi
if [ "${UUID_LINKEDIT_SWEEP:-0}" = 1 ]; then
  test "${PADDING_SWEEP:-0}" = 0
  test "${UUID_DOMAIN_SWEEP:-0}" = 0
  test "${UUID_BOUNDARY_SWEEP:-0}" = 0
  rows=(arm64:iphonesimulator:ios-simulator:17.0 x86_64:iphonesimulator:ios-simulator:17.0)
  fixtures=(symbols0 symbols100 symbols500 symbols900 symbols1300 symbols1800 symbols2500)
  if [ "${UUID_FINE_BOUNDARY:-0}" = 1 ]; then
    rows=(x86_64:iphonesimulator:ios-simulator:17.0)
    fixtures=()
    for ((n=445;n<=475;n++)); do fixtures+=("symbols$n"); done
  fi
  modes=(default)
  for kind in "${fixtures[@]}"; do
    python3 - "${kind#symbols}" > "evidence/$kind.s" <<'PY'
import sys
n=int(sys.argv[1])
print(".text\n.globl _main\n_main:\n ret")
print(".section __DATA,__data")
for i in range(n):
    name=f"_uuid_layout_control_{i:05d}"
    print(f".globl {name}\n{name}:\n.byte 0x5a")
PY
  done
fi
for row in "${rows[@]}"; do
  IFS=: read -r arch sdk platform minimum <<< "$row"
  id="$arch-$platform"
  for kind in "${fixtures[@]}"; do
  dir="evidence/$id"; fixture=evidence/fixture.s
  if [ "${PADDING_SWEEP:-0}" = 1 ] || [ "${UUID_DOMAIN_SWEEP:-0}" = 1 ] || [ "${UUID_BOUNDARY_SWEEP:-0}" = 1 ] || [ "${UUID_LINKEDIT_SWEEP:-0}" = 1 ]; then dir="$dir/$kind"; fi
  if [ "$kind" = aligned ]; then fixture=evidence/aligned.s; fi
  if [ "$kind" = filled ]; then fixture=evidence/filled.s; fi
  if [[ "$kind" = size* || "$kind" = symbols* ]]; then fixture="evidence/$kind.s"; fi
  mkdir -p "$dir"
  root=$(xcrun --sdk "$sdk" --show-sdk-path)
  version=$(xcrun --sdk "$sdk" --show-sdk-version)
  xcrun --sdk "$sdk" --show-sdk-build-version > "$dir/sdk-build.txt"
  cc=$(xcrun --sdk "$sdk" --find clang)
  target="$arch-apple-$platform$minimum"
  case "$platform" in ios-simulator) target="$arch-apple-ios$minimum-simulator";; macos) target="$arch-apple-macos$minimum";; esac
  "$cc" -target "$target" -isysroot "$root" -c "$fixture" -o "$dir/main.o"
  printf '%s\n' "$arch" "$platform" "$minimum" "$version" "$target" > "$dir/profile.txt"
  lane_modes=("${modes[@]}")
  if [ "${UUID_DOMAIN_SWEEP:-0}" = 1 ] && [ "$platform" = ios ]; then
    lane_modes+=(no-encryption pad10000-no-encryption)
  fi
  if [ "${UUID_BOUNDARY_SWEEP:-0}" = 1 ] && [ "$platform" = ios ]; then lane_modes+=(no-encryption); fi
  for mode in "${lane_modes[@]}"; do
    out="$dir/$mode"; mkdir -p "$out"
    common=(-arch "$arch" -platform_version "$platform" "$minimum" "$version" -syslibroot "$root" -lSystem -e _main -no_adhoc_codesign "$dir/main.o")
    if [ "$mode" = default ]; then
      "$linker" "${common[@]}" -o "$out/fixture"
    elif [ "$mode" = no-encryption ]; then
      "$linker" "${common[@]}" -no_encryption -o "$out/fixture"
    elif [ "$mode" = pad10000-no-encryption ]; then
      "$linker" "${common[@]}" -headerpad 10000 -no_encryption -o "$out/fixture"
    elif [ "$mode" = no-uuid ]; then
      "$linker" "${common[@]}" -no_uuid -o "$out/fixture"
    else
      "$linker" "${common[@]}" -headerpad "${mode#pad}" -o "$out/fixture"
    fi
    xcrun otool -l "$out/fixture" > "$out/macho.txt"
    (cd "$out" && shasum -a 256 fixture > SHA256SUMS)
  done
  done
done
