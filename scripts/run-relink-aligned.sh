#!/usr/bin/env bash
set -euo pipefail
umask 022
mkdir -p evidence/aligned/handmade-ios.app
source scripts/prepare-relink-tools.sh
sourcehash=$(jq -er .hash evidence/application.json)
if [ "$SDK" = bitten-darwin ] || [ "$SDK" = zig-darwin ]; then
  ref=apple/handmade-c
  cmp candidate/profile.json evidence/profile.json
  test "$(jq -er .hash candidate/application.json)" = "$sourcehash"
  test "$(cat "$ref/source-hash.txt")" = "$sourcehash"
  (cd candidate/own-retargeted && sha256sum -c SHA256SUMS)
  # The research compile SHA manifest used a workspace-relative path.
  (cd candidate && test "$(sha256sum main.o | cut -d' ' -f1)" = "$(cut -d' ' -f1 object.sha256)")
  cp candidate/main.o evidence/main.o
  cp candidate/own-retargeted/libSystem.tbd evidence/original.tbd
  cp candidate/own-retargeted/payload.tar evidence/original-payload.tar
  cp candidate/inputs.sha256 evidence/candidate-inputs.txt
  if [ "$SDK" = zig-darwin ]; then
    cp candidate/zig-stub.sha256 evidence/upstream-stub.sha256
    cp candidate/zig-package.txt evidence/zig-package.txt
    cat candidate/zig-package.txt candidate/header-tree-hash.txt candidate/zig-stub.sha256 >> evidence/candidate-inputs.txt
  else
    cp candidate/upstream-stub.sha256 evidence/upstream-stub.sha256
  fi
elif [ "$SDK" = osxcross-open ]; then
  ref=apple/handmade-c
  cmp candidate/handmade-profile.json evidence/profile.json
  test "$(jq -er .hash candidate/application.json)" = "$sourcehash"
  test "$(cat "$ref/source-hash.txt")" = "$sourcehash"
  (cd candidate/apple-aligned && sha256sum -c SHA256SUMS)
  cp candidate/main.o evidence/main.o
  cp candidate/apple-aligned.tbd evidence/original.tbd
  cp candidate/apple-aligned/payload.tar evidence/original-payload.tar
  cat candidate/original-sdk-hash.txt candidate/apple-aligned-input-hash.txt > evidence/candidate-inputs.txt
else
  ref=apple/open-llvm
  cmp candidate/handmade-profile.json evidence/profile.json
  cmp apple/profile.json evidence/profile.json
  test "$(cat candidate/handmade-c/source-hash.txt)" = "$sourcehash"
  test "$(cat apple/source-hash.txt)" = "$sourcehash"
  (cd candidate/handmade-c && sha256sum -c SHA256SUMS && sha256sum -c object.sha256)
  cp candidate/handmade-c/main.o evidence/main.o
  cp candidate/handmade-c/payload.tar evidence/original-payload.tar
  nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.graphics-gd.source)" > evidence/graphics-source.json
  test "$(jq -er .hash evidence/graphics-source.json)" = "$(jq -er .hash candidate/sdk-source.json)"
  src=$(jq -er .storePath evidence/graphics-source.json)
  cp "$src/cmd/gd/internal/builder/bundled/ios/lib/libSystem.tbd" evidence/original.tbd
  cp candidate/sdk-hash.txt evidence/candidate-inputs.txt
fi
(cd "$ref" && sha256sum -c SHA256SUMS)
cp "$ref/payload.tar" evidence/apple-payload.tar
cp "$ref/main.o" evidence/apple-main.o
cp "$ref/macho.txt" evidence/apple-macho.txt
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "$ref/macho.txt")
compatibility=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "$ref/macho.txt")
python3 scripts/align-libsystem-version.py evidence/original.tbd evidence/aligned/libSystem.tbd "$current" "$compatibility"
# The generated OSXCross stub exports __mh_execute_header, which is
# an executable-specific synthetic symbol provided by the linker.
# Test excluding this erroneous library export as a separate input
# correction; do not copy Apple exports or rewrite binary bytes.
if [ "$SDK" = osxcross-open ]; then
  cp evidence/aligned/libSystem.tbd evidence/version-only.tbd
  python3 - <<'PY'
import pathlib,re
p=pathlib.Path("evidence/aligned/libSystem.tbd")
text=p.read_text()
text,n=re.subn(r'(?<![A-Za-z0-9_])__mh_execute_header[ \t]*,[ \t]*','',text)
assert n==1, n
p.write_text(text)
PY
  diff -u evidence/version-only.tbd evidence/aligned/libSystem.tbd > evidence/synthetic-export.diff || test "$?" = 1
fi
diff -u evidence/original.tbd evidence/aligned/libSystem.tbd > evidence/input.diff || test "$?" = 1
(cd evidence && sha256sum main.o original.tbd aligned/libSystem.tbd > inputs.sha256)
lane=device; if [[ "$TARGET" == *simulator ]]; then lane=simulator; fi
args=(-target "$TARGET" -nostdlib -fuse-ld=lld --ld-path="$(command -v ld64.lld)")
while IFS= read -r f; do args+=("$f"); done < <(jq -r --arg lane "$lane" '.unsignedFlags[], .platformFlags[$lane][]' evidence/profile.json)
d=evidence/aligned
cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
clang "${args[@]}" -L "$d" evidence/main.o -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 || { cat "$d/link.log"; exit 1; }
chmod 755 "$d/handmade-ios.app/handmade-ios"
chmod 644 "$d/handmade-ios.app/Info.plist"
llvm-objdump --macho --private-headers "$d/handmade-ios.app/handmade-ios" > "$d/macho.txt"
if grep -q LC_CODE_SIGNATURE "$d/macho.txt"; then exit 1; fi
tarflags=()
while IFS= read -r f; do tarflags+=("$f"); done < <(jq -r '.tarFlags[]' evidence/profile.json)
tar "${tarflags[@]}" -cf "$d/payload.tar" -C "$d" handmade-ios.app
(cd "$d" && sha256sum payload.tar > SHA256SUMS)
diff -u evidence/apple-macho.txt "$d/macho.txt" > evidence/macho.diff || test "$?" = 1
cat evidence/macho.diff
for f in original-payload.tar apple-payload.tar aligned/payload.tar; do sha256sum "evidence/$f"; done
