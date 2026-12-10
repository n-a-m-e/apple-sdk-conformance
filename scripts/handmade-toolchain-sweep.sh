#!/usr/bin/env bash
source scripts/handmade-toolchain-common.sh
out=results
mkdir -p "$out"
printf '%s\n' "$profile" > "$out/profile.json"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
cmp native/profile.json "$out/profile.json"
test "$sourcehash" = "$(cat native/source-hash.txt)"
(cd native && sha256sum -c object.sha256)
(cd native/default && sha256sum -c SHA256SUMS)
cp native/default/payload.tar "$out/native-payload.tar"
cp native/main.o "$out/native-main.o"
source scripts/handmade-toolchain-setup.sh
# Compile the unchanged reference from pinned open public headers; no
# previous object is used for this independent compiler-version probe.
nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.mine-darwin.source)" > "$out/compiler-header-source.json"
headers=$(jq -er .storePath "$out/compiler-header-source.json")/sdk/include
"$cc" -target "$TARGET" -nostdlibinc -isystem "$headers" "${flags[@]}" "${metadata[@]}" -c "$app/main.c" -o "$out/compiled.o" > "$out/compile.log" 2>&1 || echo compile-failed > "$out/compiler-status.txt"
printf '%s\n' "$(same "$out/compiled.o" native/main.o)" > "$out/compiler-object-match.txt"
if [ -f "$out/compiled.o" ]; then sha256sum "$out/compiled.o" > "$out/compiled.sha256"; fi
printf 'sdk\tclassification\tvariant\tobject-vs-native\tpayload-vs-native\tpayload-vs-classic\tsha256\n' > "$out/report.tsv"
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' native/default/macho.txt)
compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' native/default/macho.txt)
[[ "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$compat" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
while IFS= read -r row; do
  sdk=$(jq -er .sdk <<< "$row"); class=$(jq -er .classification <<< "$row")
  src="inputs/$sdk"; d="$out/$sdk"; mkdir -p "$d"
  if [ "$(cat "$src/status.txt")" != ready ]; then
    printf '%s\t%s\tprepare-failed\tmissing\tmissing\tmissing\t-\n' "$sdk" "$class" >> "$out/report.tsv"; continue
  fi
  (cd "$src" && sha256sum -c SHA256SUMS)
  objmatch=$(same "$src/main.o" native/main.o)
  cp "$src/SHA256SUMS" "$d/input.sha256"
  cp "$src/provenance.json" "$d/provenance.json"
  cp "$src/main.o" "$d/main.o"
  # Only candidate input library metadata is aligned, not output bytes.
  lib="$d/library"; mkdir -p "$lib"
  rootargs=()
  if [ -d "$src/sysroot" ]; then rootargs=(-isysroot "$PWD/$src/sysroot"); fi
  if [ "$sdk" = tinygo-macos ]; then
    if ! "$cc" -target "$TARGET" --ld-path="$linker" -nostdlib -dynamiclib "${unsigned[@]}" -Wl,-install_name,/usr/lib/libSystem.B.dylib "-Wl,-compatibility_version,$compat" "-Wl,-current_version,$current" "$src/libSystem.s" -o "$lib/libSystem.dylib" > "$d/stub-build.log" 2>&1; then
      printf '%s\t%s\tstub-build-failed\t%s\tmissing\tmissing\t-\n' "$sdk" "$class" "$objmatch" >> "$out/report.tsv"; continue
    fi
  else
    python3 scripts/align-libsystem-version.py "$src/libSystem.tbd" "$lib/libSystem.tbd" "$current" "$compat"
  fi
  variants=(default no-encryption chained chained-no-encryption no-uuid-control)
  if [ "$sdk" = minidarwin ]; then variants+=(original-binder-absent); fi
  for variant in "${variants[@]}"; do
    dest="$d/$variant"; mkdir -p "$dest/handmade-ios.app"
    cp "$app/handmade-ios.app/Info.plist" "$dest/handmade-ios.app/"
    extra=(); libpath="$lib"
    case "$variant" in
      no-encryption) extra=(-Wl,-no_encryption);;
      chained) extra=(-Wl,-fixup_chains);;
      chained-no-encryption) extra=(-Wl,-fixup_chains -Wl,-no_encryption);;
      no-uuid-control) extra=(-Wl,-no_uuid);;
      original-binder-absent)
        libpath="$dest/library"; mkdir -p "$libpath"
        python3 scripts/align-libsystem-version.py "$src/no-binder.tbd" "$libpath/libSystem.tbd" "$current" "$compat";;
    esac
    args=(-target "$TARGET" --ld-path="$linker" -nostdlib "${rootargs[@]}" "${unsigned[@]}" "-Wl,-platform_version,$platform,$deployment,$sdkversion" "${extra[@]}" -L "$libpath" "$src/main.o" -lSystem)
    "$cc" "${args[@]}" -### -o "$dest/handmade-ios.app/handmade-ios" > "$dest/driver.txt" 2>&1 || true
    if "$cc" "${args[@]}" -o "$dest/handmade-ios.app/handmade-ios" > "$dest/link.log" 2>&1 && package "$dest"; then
      diagnose "$dest"
      for f in structure unwind symbols bindings; do
        diff -u "native/default/$f.txt" "$dest/$f.txt" > "$dest/$f.diff" || true
      done
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$sdk" "$class" "$variant" "$objmatch" "$(same "$dest/payload.tar" native/default/payload.tar)" "$(same "$dest/payload.tar" native/classic/payload.tar)" "$(sha256sum "$dest/payload.tar"|cut -d' ' -f1)" >> "$out/report.tsv"
    else
      printf '%s\t%s\t%s\t%s\tmissing\tmissing\t-\n' "$sdk" "$class" "$variant" "$objmatch" >> "$out/report.tsv"
    fi
  done
done < inputs/lanes.jsonl
cat "$out/report.tsv" | tee -a "$GITHUB_STEP_SUMMARY"
