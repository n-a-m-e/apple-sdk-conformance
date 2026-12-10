#!/usr/bin/env bash
# TinyGo assembly stubs are link-only SDK controls; never copy Apple exports.
source scripts/handmade-toolchain-common.sh
out=results; mkdir -p "$out/tinygo"
src=inputs/tinygo-macos
test "$(cat "$src/status.txt")" = ready
(cd "$src" && sha256sum -c SHA256SUMS)
cmp native/profile.json "$out/profile.json"
test "$sourcehash" = "$(cat native/source-hash.txt)"
(cd native && sha256sum -c object.sha256)
for route in default classic; do (cd "native/$route" && sha256sum -c SHA256SUMS); done
cp "$src/provenance.json" "$out/tinygo/provenance.json"
cp "$src/main.o" "$out/tinygo/main.o"
nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.tinygo-macos.source)" > "$out/tinygo/source.json"
tiny=$(jq -er .storePath "$out/tinygo/source.json")
jq -er .hash "$out/tinygo/source.json" > "$out/tinygo/source-hash.txt"
cmp "$src/libSystem.s" "$tiny/src/x86_64/libSystem.s"
cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.clang-unwrapped")/bin/clang"
lld="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.lld")/bin/ld64.lld"
classic=$(cat "$out/linker-path.txt"); test -x "$classic"
# The cctools build script is a subprocess; restore its shared library path.
export LD_LIBRARY_PATH="$RUNNER_TEMP/current-cctools/lib:$RUNNER_TEMP/current-cctools/lib64:${LD_LIBRARY_PATH:-}"
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
"$cc" --version > "$out/tinygo/compiler.txt"
"$lld" --version > "$out/tinygo/stub-linker.txt"
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' native/classic/macho.txt)
compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' native/classic/macho.txt)
printf 'assembly\tstub-linker\tobject\tvariant\tstatus\n' > "$out/tinygo/report.tsv"
for assembly in upstream-makefile architecture-specific; do
  asm="$tiny/src/x86_64/libSystem.s"
  if [ "$assembly" = architecture-specific ]; then asm="$tiny/src/$arch/libSystem.s"; fi
  for stub_linker in lld classic; do
    d="$out/tinygo/$assembly/$stub_linker"; mkdir -p "$d/library"
    cp "$asm" "$d/library/libSystem.s"
    tool="$lld"; if [ "$stub_linker" = classic ]; then tool="$classic"; fi
    if ! "$cc" -target "$TARGET" --ld-path="$tool" -nostdlib -dynamiclib "${unsigned[@]}" "-Wl,-platform_version,$platform,$deployment,$sdkversion" -Wl,-install_name,/usr/lib/libSystem.B.dylib "-Wl,-current_version,$current" "-Wl,-compatibility_version,$compat" "$asm" -o "$d/library/libSystem.dylib" > "$d/stub.log" 2>&1; then
      printf '%s\t%s\t-\t-\tstub-failed\n' "$assembly" "$stub_linker" >> "$out/tinygo/report.tsv"
      head -n 15 "$d/stub.log"; continue
    fi
    # Test the original candidate object and a fresh compile with its own headers.
    fresh="$d/fresh.o"
    if ! "$cc" -target "$TARGET" -nostdlibinc -isystem "$tiny/src/usr/include" "${flags[@]}" "${metadata[@]}" -c "$app/main.c" -o "$fresh" > "$d/compile.log" 2>&1; then
      head -n 15 "$d/compile.log"; rm -f "$fresh"
    fi
    for object in prior fresh; do
      obj="$src/main.o"; if [ "$object" = fresh ]; then obj="$fresh"; fi
      if [ ! -f "$obj" ]; then printf '%s\t%s\t%s\t-\tcompile-failed\n' "$assembly" "$stub_linker" "$object" >> "$out/tinygo/report.tsv"; continue; fi
      for variant in default chained; do
        dest="$d/$object/$variant"; mkdir -p "$dest/handmade-ios.app"
        cp "$app/handmade-ios.app/Info.plist" "$dest/handmade-ios.app/"
        cp "$obj" "$dest/main.o"
        cp "$d/library/libSystem.dylib" "$dest/"
        cp "$d/library/libSystem.s" "$dest/"
        (cd "$dest" && sha256sum main.o libSystem.* > inputs.sha256)
        extra=(); if [ "$variant" = chained ]; then extra=(-fixup_chains); fi
        if "$classic" -arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -no_adhoc_codesign "${extra[@]}" -L "$d/library" "$dest/main.o" -lSystem -o "$dest/handmade-ios.app/handmade-ios" > "$dest/link.log" 2>&1 && package "$dest"; then
          diagnose "$dest"
          state=$(same "$dest/payload.tar" native/classic/payload.tar)
          echo "TinyGo $assembly $stub_linker $object $variant: $state; object=$(same "$dest/main.o" native/main.o)"
        else state=link-failed; head -n 12 "$dest/link.log"; fi
        printf '%s\t%s\t%s\t%s\t%s\n' "$assembly" "$stub_linker" "$object" "$variant" "$state" >> "$out/tinygo/report.tsv"
      done
    done
  done
done
cat "$out/tinygo/report.tsv" | tee -a "$GITHUB_STEP_SUMMARY"
