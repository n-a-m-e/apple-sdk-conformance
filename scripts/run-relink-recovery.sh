#!/usr/bin/env bash
set -euo pipefail
umask 022
mkdir -p evidence
source scripts/prepare-relink-tools.sh
hash=$(jq -er .hash evidence/application.json)
lane=device; ref=apple/open-llvm; hashfile=apple/source-hash.txt
if [[ "$TARGET" == *simulator ]]; then lane=simulator; ref=apple/handmade-c; hashfile="$ref/source-hash.txt"; else cmp apple/profile.json evidence/profile.json; fi
test "$(cat "$hashfile")" = "$hash"
test "$(jq -er .hash reference/reference-source.json)" = "$hash"
test "$(jq -er .hash candidate/application.json)" = "$hash"
cmp candidate/profile.json evidence/profile.json
for d in reference "$ref" candidate/retargeted; do (cd "$d" && sha256sum -c SHA256SUMS); done
cmp reference/main.o "$ref/main.o"
cp reference/main.o evidence/shared-reference.o
cp "$ref/payload.tar" evidence/apple-payload.tar
cp candidate/retargeted/payload.tar evidence/previous-payload.tar
cp candidate/retargeted/libSystem.tbd evidence/retargeted.tbd
cp candidate/inputs.sha256 evidence/candidate-inputs.txt
# Reverify that the original stub is the pinned upstream file,
# not something constructed from our reference's undefined symbols.
nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.$SDK.source)" > evidence/sdk-source.json
source=$(jq -er .storePath evidence/sdk-source.json)
case "$SDK" in
  pli-darwin) original="$source/platform/darwin-sdk/usr/lib/libSystem.tbd";;
  zero-csharp-darwin) original="$source/mac/libSystem.tbd";;
  *) exit 1;;
esac
cmp "$original" candidate/stubs/libSystem.tbd
sed -E '/targets:/ {s/arm64-macos/arm64-ios/g;s/x86_64-macos/x86_64-ios-simulator/g;}' "$original" > evidence/verified-retargeted.tbd
cmp evidence/verified-retargeted.tbd evidence/retargeted.tbd
args=(-target "$TARGET" -nostdlib -fuse-ld=lld --ld-path="$(command -v ld64.lld)")
while IFS= read -r f; do args+=("$f"); done < <(jq -r --arg lane "$lane" '.unsignedFlags[], .platformFlags[$lane][]' evidence/profile.json)
tarflags=()
while IFS= read -r f; do tarflags+=("$f"); done < <(jq -r '.tarFlags[]' evidence/profile.json)
mkdir -p evidence/apple-extracted
tar -xf "$ref/payload.tar" -C evidence/apple-extracted
llvm-nm -m evidence/apple-extracted/handmade-ios.app/handmade-ios > evidence/apple-symbols.txt
link_stage() {
  local stage="$1" input="$2" d="evidence/$1" rc=0
  mkdir -p "$d/handmade-ios.app"
  cp "$input" "$d/libSystem.tbd"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  clang "${args[@]}" -L "$d" evidence/shared-reference.o -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 || rc=$?
  echo "$rc" > "$d/link.exit"
  cat "$d/link.log"
  [ "$rc" = 0 ] || return 0
  chmod 755 "$d/handmade-ios.app/handmade-ios"
  chmod 644 "$d/handmade-ios.app/Info.plist"
  llvm-objdump --macho --private-headers "$d/handmade-ios.app/handmade-ios" > "$d/macho.txt"
  if grep -q LC_CODE_SIGNATURE "$d/macho.txt"; then exit 1; fi
  llvm-nm -m "$d/handmade-ios.app/handmade-ios" > "$d/symbols.txt"
  diff -u evidence/apple-symbols.txt "$d/symbols.txt" > "$d/symbols.diff" || test "$?" = 1
  cat "$d/symbols.diff"
  tar "${tarflags[@]}" -cf "$d/payload.tar" -C "$d" handmade-ios.app
  (cd "$d" && sha256sum payload.tar libSystem.tbd > SHA256SUMS)
  echo "$stage:"
  cat "$d/SHA256SUMS"
}
link_stage retargeted-replay evidence/retargeted.tbd
cmp evidence/retargeted-replay/payload.tar evidence/previous-payload.tar
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "$ref/macho.txt")
compatibility=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "$ref/macho.txt")
python3 scripts/align-libsystem-version.py evidence/retargeted.tbd evidence/version-only.tbd "$current" "$compatibility"
link_stage metadata-only evidence/version-only.tbd
# This is a documented ABI control, not a new independent SDK.
# LLVM's Mach-O linker expects the unprefixed dyld_stub_binder
# symbol (lld/MachO/SyntheticSections.cpp). No Apple exports are copied.
# Zero C# already names the binder, but prepends an extra underscore.
# PL/I omits it, so explicitly label its addition as supplementation.
if [ "$SDK" = zero-csharp-darwin ]; then
  python3 - <<'PY'
import pathlib,re
p=pathlib.Path("evidence/version-only.tbd")
t,n=re.subn(r"(?<![A-Za-z0-9_])_dyld_stub_binder(?![A-Za-z0-9_])","dyld_stub_binder",p.read_text())
assert n==1
pathlib.Path("evidence/binder-input.tbd").write_text(t)
PY
  stage=binder-spelling-corrected
else
  python3 scripts/declare-runtime-binder.py evidence/version-only.tbd evidence/binder-input.tbd "$TARGET"
  stage=binder-supplemented
fi
diff -u evidence/version-only.tbd evidence/binder-input.tbd > evidence/binder-input.diff || test "$?" = 1
link_stage "$stage" evidence/binder-input.tbd
(cd evidence && sha256sum shared-reference.o retargeted.tbd version-only.tbd binder-input.tbd > inputs.sha256)
