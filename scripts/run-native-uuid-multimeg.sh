#!/usr/bin/env bash
# Distinct page data and large real native domains; no SDK files exported.
set -euo pipefail
mkdir -p evidence
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
linker=$(xcrun --find ld)
"$linker" -version_details > evidence/linker.txt 2>&1 || "$linker" -v > evidence/linker.txt 2>&1
unset RC_UUID_SALT
for size in 2097152 8388608 16777216; do
  # Distinct deterministic 16 KiB pages make page reordering detectable.
  # Repeated 32-byte values within each page keep CI artifacts small.
  python3 - "$size" "$PWD/evidence/data-$size.bin" <<'PY'
import hashlib,struct,sys
from pathlib import Path
n=int(sys.argv[1])
with Path(sys.argv[2]).open("wb") as f:
    for i in range(n//16384):
        page=hashlib.sha256(b"uuid-page-control"+struct.pack("<Q",i)).digest()*512
        f.write(page)
PY
  printf '.text\n.globl _main\n_main:\n ret\n.section __TEXT,__const\n.incbin "%s"\n' "$PWD/evidence/data-$size.bin" > "evidence/size$size.s"
  for lane in arm64-ios x86_64-ios-simulator; do
    case "$lane" in
      arm64-ios) arch=arm64; sdk=iphoneos; platform=ios; target=arm64-apple-ios17.0;;
      x86_64-ios-simulator) arch=x86_64; sdk=iphonesimulator; platform=ios-simulator; target=x86_64-apple-ios17.0-simulator;;
    esac
    root=$(xcrun --sdk "$sdk" --show-sdk-path)
    version=$(xcrun --sdk "$sdk" --show-sdk-version)
    cc=$(xcrun --sdk "$sdk" --find clang)
    d="$PWD/evidence/$lane/size$size"; mkdir -p "$d"
    "$cc" -target "$target" -isysroot "$root" -c "evidence/size$size.s" -o "$d/main.o"
    (cd "$d" && shasum -a 256 main.o > object.sha256)
    shasum -a 256 "evidence/data-$size.bin" | cut -d' ' -f1 > "$d/data.sha256"
    printf '%s\n' "$arch" "$platform" "$version" "$target" > "$d/profile.txt"
    for mode in unsigned signed; do
      out="$d/$mode"; mkdir -p "$out"
      signing=-no_adhoc_codesign
      if [ "$mode" = signed ]; then signing=-adhoc_codesign; fi
      "$linker" -arch "$arch" -platform_version "$platform" 17.0 "$version" -syslibroot "$root" -lSystem -e _main "$signing" "$d/main.o" -o "$out/fixture"
      (cd "$out" && shasum -a 256 fixture > SHA256SUMS)
    done
    # Keep objects and source digests, not a redundant standalone data file.
  done
  rm "evidence/data-$size.bin"
done
