#!/usr/bin/env bash
source scripts/handmade-toolchain-common.sh
out=results
mkdir -p "$out/direct"
printf 'sdk\tvariant\tstatus\n' > "$out/direct/report.tsv"
test -f "$out/linker-path.txt"
linker=$(cat "$out/linker-path.txt"); test -x "$linker"
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
# Replay both official reference routes; inspect their real command lines.
for route in default classic; do
  (cd "native/$route" && sha256sum -c SHA256SUMS)
  cp "native/$route/driver.txt" "$out/direct/$route-driver.txt"
done
# Separate direct ld invocation from driver heuristics. These are normal
# documented input options, not binary normalization or UUID injection.
for sdk in apple-sdk-gen puredarwin minidarwin tinygo-macos; do
  src="inputs/$sdk"; lib="$out/$sdk/library"
  [ -d "$lib" ] || continue
  root=()
  if [ -d "$src/sysroot" ]; then root=(-syslibroot "$PWD/$src/sysroot"); fi
  variants=(direct-default direct-chained direct-no-encryption direct-chained-no-encryption direct-no-fixup-chains direct-no-compact-unwind)
  if [ "$sdk" = minidarwin ]; then variants+=(direct-binder-absent direct-binder-absent-chained); fi
  for variant in "${variants[@]}"; do
    d="$out/direct/$sdk/$variant"
    mkdir -p "$d/handmade-ios.app"
    cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
    extra=(); libpath="$lib"
    case "$variant" in
      direct-chained) extra=(-fixup_chains);;
      direct-no-encryption) extra=(-no_encryption);;
      direct-chained-no-encryption) extra=(-fixup_chains -no_encryption);;
      direct-no-fixup-chains) extra=(-no_fixup_chains);;
      direct-no-compact-unwind) extra=(-no_compact_unwind);;
      direct-binder-absent|direct-binder-absent-chained)
        libpath="$out/$sdk/original-binder-absent/library"
        if [ "$variant" = direct-binder-absent-chained ]; then extra=(-fixup_chains); fi;;
    esac
    input=$(find "$libpath" -maxdepth 1 -type f \( -name 'libSystem.tbd' -o -name 'libSystem.dylib' \) -print -quit)
    test -n "$input" || continue
    cp "$src/main.o" "$d/main.o"
    cp "$input" "$d/$(basename "$input")"
    (cd "$d" && sha256sum main.o libSystem.* > inputs.sha256)
    args=(-arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -no_adhoc_codesign "${root[@]}" "${extra[@]}" -L "$libpath" "$src/main.o" -lSystem -o "$d/handmade-ios.app/handmade-ios")
    printf '%s\n' "$linker" "${args[@]}" > "$d/command.txt"
    if "$linker" "${args[@]}" > "$d/link.log" 2>&1 && package "$d"; then
      diagnose "$d"
      for route in default classic; do
        for f in structure unwind bindings symbols; do
          diff -u "native/$route/$f.txt" "$d/$f.txt" > "$d/$route-$f.diff" || true
        done
      done
      printf '%s\t%s\tsuccess\n' "$sdk" "$variant" >> "$out/direct/report.tsv"
      printf 'direct %s %s modern=%s classic=%s\n' "$sdk" "$variant" "$(same "$d/payload.tar" native/default/payload.tar)" "$(same "$d/payload.tar" native/classic/payload.tar)"
    else
      printf '%s\t%s\tfailed\n' "$sdk" "$variant" >> "$out/direct/report.tsv"
    fi
  done
done
