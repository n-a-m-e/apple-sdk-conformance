#!/usr/bin/env bash
# Original retarget test executor, with assembly outputs supplied by the caller.
set -euo pipefail
test -d "$SYSROOT"
nix hash path "$SYSROOT" > "$EVIDENCE/original-sdk-hash.txt"
{ uname -a; echo "image=${ImageOS:-unknown}/${ImageVersion:-unknown}"; } > "$EVIDENCE/host.txt"
app=$(jq -er .storePath "$EVIDENCE/application.json")
(cd reference && sha256sum -c SHA256SUMS)
test "$(jq -er .hash reference/reference-source.json)" = "$(jq -er .hash "$EVIDENCE/application.json")"
clang --version > "$EVIDENCE/compiler.txt"
ld64.lld --version >> "$EVIDENCE/compiler.txt"
profile=()
while IFS= read -r flag; do profile+=("$flag"); done < <(jq -r ".flags[]" "$PROFILE_JSON")
metadata=()
while IFS= read -r flag; do metadata+=("$flag"); done < <(jq -r ".metadataFlags[]" "$PROFILE_JSON")
open_link=()
while IFS= read -r flag; do open_link+=("$flag"); done < <(jq -r ".openLinkFlags[]" "$PROFILE_JSON")
unsigned=()
while IFS= read -r flag; do unsigned+=("$flag"); done < <(jq -r ".unsignedFlags[]" "$PROFILE_JSON")
lane=device; if [[ "$TARGET" == *simulator ]]; then lane=simulator; fi
platform_flags=()
while IFS= read -r flag; do platform_flags+=("$flag"); done < <(jq -r ".platformFlags.$lane[]" "$PROFILE_JSON")
test "$TARGET" = "$(jq -er ".targets.$lane" "$PROFILE_JSON")"
common=(-target "$TARGET" -isysroot "$SYSROOT" "${profile[@]}" "${metadata[@]}")
if [ "$SDK" = xenolith-open ]; then common+=(-isystem "$SYSROOT/include_libc"); fi
link=("${open_link[@]}" --ld-path="$(command -v ld64.lld)" "${unsigned[@]}" "${platform_flags[@]}")
printf '%s\n' "${common[@]}" "${link[@]}" > "$EVIDENCE/flags.txt"
rc=0
clang "${common[@]}" -c "$app/main.c" -o "$EVIDENCE/main.o" > "$EVIDENCE/compile.log" 2>&1 || rc=$?
echo "$rc" > "$EVIDENCE/compile.exit"
cat "$EVIDENCE/compile.log"
test "$rc" = 0
bash scripts/record-compiled-object.sh "$EVIDENCE"
mkdir -p "$RUNNER_TEMP/handmade-ios.app"
bundle="$RUNNER_TEMP/handmade-ios.app"
cp "$app/handmade-ios.app/Info.plist" "$bundle/"
chmod 644 "$bundle/Info.plist"
package() {
  local out="$1"
  mkdir -p "$out"
  chmod 755 "$bundle/handmade-ios"
  llvm-objdump --macho --private-headers "$bundle/handmade-ios" > "$out/macho.txt"
  grep -q MH_EXECUTE "$out/macho.txt" || grep -Eiq '[[:space:]]EXECUTE[[:space:]]' "$out/macho.txt"
  if grep -q LC_CODE_SIGNATURE "$out/macho.txt"; then return 1; fi
  if [[ "$TARGET" == *simulator ]]; then grep -Ei 'IOSSIMULATOR|iOS Simulator|platform[[:space:]]+7' "$out/macho.txt"; else grep -Ei 'platform[[:space:]]+(IOS|2)([[:space:]]|$)' "$out/macho.txt"; fi
  bash scripts/package-canonical-app.sh "$PROFILE_JSON" "$bundle" "$out"
  diff -u reference/macho.txt "$out/macho.txt" > "$out/macho.diff" || true
  echo "Payload SHA-256 ($(basename "$out")):"
  cat "$out/SHA256SUMS"
  echo "Mach-O differences from generated reference:"
  cat "$out/macho.diff"
  llvm-nm -m "$bundle/handmade-ios" > "$out/symbols.txt"
  llvm-objdump --macho --bind --lazy-bind --indirect-symbols "$bundle/handmade-ios" > "$out/bindings.txt"
  cat "$out/symbols.txt"
  if [ -f apple/handmade-c/macho.txt ]; then
    diff -u apple/handmade-c/macho.txt "$out/macho.txt" > "$out/apple-macho.diff" || true
  fi
}
rc=0
clang "${common[@]}" "${link[@]}" "$EVIDENCE/main.o" -o "$bundle/handmade-ios" > "$EVIDENCE/original-link.log" 2>&1 || rc=$?
echo "$rc" > "$EVIDENCE/original-link.exit"
if [ "$rc" = 0 ]; then
  if ! package "$EVIDENCE/original"; then echo original-package-or-target-failed > "$EVIDENCE/original-package-status.txt"; fi
else cat "$EVIDENCE/original-link.log"; fi
mkdir -p "$RUNNER_TEMP/overlay"
overlay="$RUNNER_TEMP/overlay"
# Do not reuse another SDK's exports. Only retarget the upstream's own
# text stub declarations or recompile TinyGo's original stub assembly.
if [ "$SDK" = tinygo-macos ]; then
  ver=$(sed -n 's/^Libc_version[[:space:]]*[:?]*=[[:space:]]*//p' "$SOURCE/versions.inc")
  test -n "$ver"
  clang -target "$TARGET" -dynamiclib -fuse-ld=lld -nostdlib -Wl,-no_adhoc_codesign -Wl,-install_name,/usr/lib/libSystem.B.dylib -Wl,-compatibility_version,1.0.0 "-Wl,-current_version,$ver" "$SOURCE/src/x86_64/libSystem.s" -o "$overlay/libSystem.dylib"
else
  stub="$SYSROOT/usr/lib/libSystem.tbd"
  if [ "$SDK" = ravynos ]; then
    # The release may provide actual Mach-O libraries rather than TBDs.
    # Inspect only its own library files and never execute guest code.
    find "$SYSROOT" -iname '*libsystem*' -printf '%p -> %l\n' | sed "s|$SYSROOT|SDK|g" | sort > "$EVIDENCE/library-inventory.txt"
    cat "$EVIDENCE/library-inventory.txt"
    for name in libSystem.B.dylib libSystem.dylib; do
      lib="$SYSROOT/usr/lib/$name"
      if [ -f "$lib" ]; then
        cp -L "$lib" "$EVIDENCE/original.dylib"
        llvm-objdump --macho --private-headers "$lib" > "$EVIDENCE/original-dylib-macho.txt" 2>&1 || true
        llvm-nm --defined-only --extern-only "$lib" > "$EVIDENCE/original-dylib-exports.txt" 2>&1 || true
        cat "$EVIDENCE/original-dylib-macho.txt" | head -n 80
        break
      fi
    done
    if [ ! -f "$stub" ] && [ -f "$SYSROOT/usr/lib/libSystem.B.tbd" ]; then stub="$SYSROOT/usr/lib/libSystem.B.tbd"; fi
    if [ ! -f "$stub" ]; then
      echo no-original-text-stub > "$EVIDENCE/retarget-status.txt"
      exit 0
    fi
  fi
  test -f "$stub"
  cp -L "$stub" "$EVIDENCE/original.tbd"
  # Some upstreams use a separate libSystem.B.tbd.
  if ! grep -q 'tbd-version:' "$EVIDENCE/original.tbd"; then cp -L "$SYSROOT/usr/lib/libSystem.B.tbd" "$EVIDENCE/original.tbd"; fi
  sed -E '/targets:|platform:/ {s/x86_64-macos/x86_64-ios-simulator/g; s/arm64-macos/arm64-ios/g; s/, riscv64-macos//g; s/platform:[[:space:]]*macosx?$/platform: ios/;}' "$EVIDENCE/original.tbd" > "$overlay/libSystem.tbd"
  cp "$overlay/libSystem.tbd" "$EVIDENCE/retargeted.tbd"
  diff -u "$EVIDENCE/original.tbd" "$EVIDENCE/retargeted.tbd" > "$EVIDENCE/retarget.diff" || true
fi
if [ "$SDK" = tinygo-macos ]; then
  cp "$overlay/libSystem.dylib" "$EVIDENCE/retargeted.dylib"
fi
# MiniDarwin's umbrella reexports its own separately declared library
# stubs. Retarget that original dependency closure, not just the umbrella.
# The original SDK, original object and original-link evidence remain intact.
if [ "$SDK" = minidarwin ]; then
  retarget_root=$(jq -er .retargeted "$EVIDENCE/release-asset.json.sdk.json")
  common[3]="$retarget_root"
  diff -ru "$SYSROOT/usr/lib" "$retarget_root/usr/lib" > "$EVIDENCE/retargeted-dependencies.diff" || test "$?" = 1
  nix hash path "$retarget_root" > "$EVIDENCE/retargeted-dependencies-hash.txt"
  if [ "${RETARGET_SCOPE:?}" = classic-clean ]; then
    tar -cf "$EVIDENCE/retargeted-libs.tar" -C "$retarget_root" usr/lib
    tar -cf "$EVIDENCE/original-libs.tar" -C "$SYSROOT" usr/lib
  fi
fi
nix hash path "$overlay" > "$EVIDENCE/retargeted-input-hash.txt"
if [ -f "$EVIDENCE/retargeted-dependencies-hash.txt" ]; then cat "$EVIDENCE/retargeted-dependencies-hash.txt" >> "$EVIDENCE/retargeted-input-hash.txt"; fi
rc=0
clang "${common[@]}" "${link[@]}" -L "$overlay" "$EVIDENCE/main.o" -o "$bundle/handmade-ios" > "$EVIDENCE/retarget-link.log" 2>&1 || rc=$?
echo "$rc" > "$EVIDENCE/retarget-link.exit"
cat "$EVIDENCE/retarget-link.log"
if [ "$rc" != 0 ] && [ "$SDK" = ravynos ]; then echo retargeted-link-failed > "$EVIDENCE/retarget-status.txt"; exit 0; fi
test "$rc" = 0
package "$EVIDENCE/retargeted"
# Preserve generated and Apple SDK version experiments separately.
# No export list is borrowed and no application bytes are rewritten.
align() {
  local ref="$1" stage="$2" current compatibility
  current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "$ref/macho.txt")
  compatibility=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "$ref/macho.txt")
  [[ "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$compatibility" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  if [ "$SDK" = tinygo-macos ]; then
    clang -target "$TARGET" -dynamiclib -fuse-ld=lld -nostdlib -Wl,-no_adhoc_codesign -Wl,-install_name,/usr/lib/libSystem.B.dylib "-Wl,-compatibility_version,$compatibility" "-Wl,-current_version,$current" "$SOURCE/src/x86_64/libSystem.s" -o "$overlay/libSystem.dylib"
  else
    python3 "$GITHUB_WORKSPACE/scripts/align-libsystem-version.py" "$EVIDENCE/retargeted.tbd" "$overlay/libSystem.tbd" "$current" "$compatibility"
    cp "$overlay/libSystem.tbd" "$EVIDENCE/$stage.tbd"
  fi
  if [ "$SDK" = tinygo-macos ]; then cp "$overlay/libSystem.dylib" "$EVIDENCE/$stage.dylib"; fi
  nix hash path "$overlay" > "$EVIDENCE/$stage-input-hash.txt"
  if [ -f "$EVIDENCE/retargeted-dependencies-hash.txt" ]; then cat "$EVIDENCE/retargeted-dependencies-hash.txt" >> "$EVIDENCE/$stage-input-hash.txt"; fi
  clang "${common[@]}" "${link[@]}" -L "$overlay" "$EVIDENCE/main.o" -o "$bundle/handmade-ios" > "$EVIDENCE/$stage-link.log" 2>&1
  package "$EVIDENCE/$stage"
}
align reference aligned
if [[ "$TARGET" == *simulator ]]; then
  (cd apple/handmade-c && sha256sum -c SHA256SUMS)
  test "$(cat apple/handmade-c/source-hash.txt)" = "$(jq -er .hash "$EVIDENCE/application.json")"
  align apple/handmade-c apple-aligned
else
  (cd apple-device/open-llvm && sha256sum -c SHA256SUMS)
  test "$(cat apple-device/source-hash.txt)" = "$(jq -er .hash "$EVIDENCE/application.json")"
  cmp apple-device/profile.json "$PROFILE_JSON"
  align apple-device/open-llvm apple-aligned
fi
# Compare the actual Apple executable's undefined symbols and
# binding records, without modifying either application.
if [[ "$TARGET" == *simulator ]]; then apple_ref=apple/handmade-c; else apple_ref=apple-device/open-llvm; fi
mkdir -p "$RUNNER_TEMP/apple-payload"
tar -xf "$apple_ref/payload.tar" -C "$RUNNER_TEMP/apple-payload"
apple_exe="$RUNNER_TEMP/apple-payload/handmade-ios.app/handmade-ios"
llvm-nm -m "$apple_exe" > "$EVIDENCE/apple-symbols.txt"
llvm-objdump --macho --bind --lazy-bind --indirect-symbols "$apple_exe" > "$EVIDENCE/apple-bindings.txt"
diff -u "$EVIDENCE/apple-symbols.txt" "$EVIDENCE/apple-aligned/symbols.txt" > "$EVIDENCE/apple-symbols.diff" || test "$?" = 1
cat "$EVIDENCE/apple-symbols.diff"
if [ "$SDK" = minidarwin ]; then
  # Upstream rootfs.nix at the pinned revision explicitly lists
  # dyld_stub_binder as runtime-provided, not a library export.
  # First try forcing the existing linker symbol; then test a
  # separately labelled declaration of that documented runtime
  # contract, ONLY if it is absent from MiniDarwin's stubs.
  grep -Rnw --include='*.tbd' "$retarget_root/usr/lib" -e dyld_stub_binder > "$EVIDENCE/binder-providers.txt" || true
  cat "$EVIDENCE/binder-providers.txt"
  d="$EVIDENCE/binder-force"
  mkdir -p "$d"
  rc=0
  clang "${common[@]}" "${link[@]}" -L "$overlay" -Wl,-u,dyld_stub_binder "$EVIDENCE/main.o" -o "$bundle/handmade-ios" > "$d/link.log" 2>&1 || rc=$?
  echo "$rc" > "$d/link.exit"
  cat "$d/link.log"
  if [ "$rc" = 0 ]; then package "$d"; fi
  if [ ! -s "$EVIDENCE/binder-providers.txt" ] && grep -q 'dyld_stub_binder' "$EVIDENCE/apple-symbols.txt" && ! grep -q 'dyld_stub_binder' "$EVIDENCE/apple-aligned/symbols.txt"; then
    d="$EVIDENCE/runtime-binder-declared"
    mkdir -p "$d"
    python3 "$GITHUB_WORKSPACE/scripts/declare-runtime-binder.py" "$EVIDENCE/apple-aligned.tbd" "$overlay/libSystem.tbd" "$TARGET"
    cp "$overlay/libSystem.tbd" "$d/libSystem.tbd"
    diff -u "$EVIDENCE/apple-aligned.tbd" "$d/libSystem.tbd" > "$d/input.diff" || test "$?" = 1
    nix hash path "$overlay" > "$d/input-hash.txt"
    rc=0
    clang "${common[@]}" "${link[@]}" -L "$overlay" "$EVIDENCE/main.o" -o "$bundle/handmade-ios" > "$d/link.log" 2>&1 || rc=$?
    echo "$rc" > "$d/link.exit"
    cat "$d/link.log"
    if [ "$rc" = 0 ]; then package "$d"; fi
    cp "$EVIDENCE/apple-aligned.tbd" "$overlay/libSystem.tbd"
  fi
fi
if [ "$SDK" = osxcross-open ]; then
  d="$EVIDENCE/corrected-executable-export"
  mkdir -p "$d"
  python3 - "$EVIDENCE/apple-aligned.tbd" "$overlay/libSystem.tbd" <<'PY'
import pathlib,re,sys
text=pathlib.Path(sys.argv[1]).read_text()
text,n=re.subn(r'(?<![A-Za-z0-9_])__mh_execute_header[ \t]*,[ \t]*','',text)
assert n==1, n
pathlib.Path(sys.argv[2]).write_text(text)
PY
  cp "$overlay/libSystem.tbd" "$d/libSystem.tbd"
  diff -u "$EVIDENCE/apple-aligned.tbd" "$d/libSystem.tbd" > "$d/input.diff" || test "$?" = 1
  nix hash path "$overlay" > "$d/input-hash.txt"
  clang "${common[@]}" "${link[@]}" -L "$overlay" "$EVIDENCE/main.o" -o "$bundle/handmade-ios" > "$d/link.log" 2>&1
  package "$d"
  cp "$EVIDENCE/apple-aligned.tbd" "$overlay/libSystem.tbd"
fi
# Diagnostic only: explicit undefined-symbol insertion can change
# LLD's symbol table order. Do not count this as shared-profile equality.
if [ "$SDK" = osxcross-open ]; then
  grep -nE 'dyld_stub_binder|_mh_execute_header' "$EVIDENCE/apple-aligned.tbd" > "$EVIDENCE/synthetic-symbols.txt" || true
  cat "$EVIDENCE/synthetic-symbols.txt"
  for symbol in dyld_stub_binder _mh_execute_header; do
    d="$EVIDENCE/order-$symbol"
    mkdir -p "$d"
    rc=0
    clang "${common[@]}" "${link[@]}" -L "$overlay" "-Wl,-u,$symbol" "$EVIDENCE/main.o" -o "$bundle/handmade-ios" > "$d/link.log" 2>&1 || rc=$?
    echo "$rc" > "$d/link.exit"
    if [ "$rc" = 0 ]; then package "$d"; fi
  done
fi
