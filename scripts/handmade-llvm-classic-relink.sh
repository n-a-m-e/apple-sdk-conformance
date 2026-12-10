#!/usr/bin/env bash
# Mixed open-header/SDK linker diagnostic, not independent SDK qualification.
source scripts/handmade-toolchain-common.sh
out=classic-evidence; mkdir -p "$out"
linker=$(cat results/linker-path.txt); test -x "$linker"
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
(cd native/classic && sha256sum -c SHA256SUMS)
cp native/classic/payload.tar "$out/native-classic.tar"
cp results/{profile.json,linker-version.txt,source-inputs.json} "$out/"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
lib=results/minidarwin/original-binder-absent/library
cp "$lib/libSystem.tbd" "$out/library.tbd"
printf 'llvm\tvariant\tstatus\n' > "$out/report.tsv"
# The caller's pinned plan is authoritative. Direct legacy invocations retain the full registry.
versions=${LLVM_VERSIONS_JSON:-$(nix eval --impure --json --expr 'import ./ci/llvm-versions.nix {}')}
jq -e 'type=="array" and length>0 and all(.[]; test("^[0-9]+$"))' <<< "$versions" >/dev/null
while IFS= read -r version; do
  p="compiler-inputs/compiler-recovery-llvm$version-$REPLICA"
  if [ ! -f "$p/report.tsv" ]; then
    printf '%s\tmissing-compiler-evidence\tmissing\n' "$version" >> "$out/report.tsv"; continue
  fi
  cmp "$p/profile.json" "$out/profile.json"
  cmp "$p/source-hash.txt" "$out/source-hash.txt"
  cmp "$p/native.o" native/main.o
  while IFS=$'\t' read -r variant state hash; do
    src="$p/variants/$variant"
    if [ ! -f "$src/main.o" ]; then
      printf '%s\t%s\tcompile-failed\n' "$version" "$variant" >> "$out/report.tsv"; continue
    fi
    (cd "$src" && sha256sum -c SHA256SUMS)
    d="$out/$version/$variant"; mkdir -p "$d/handmade-ios.app"
    cp "$src/main.o" "$src/flags.txt" "$p/compiler.txt" "$p/compiler-pin.txt" "$p/header-hash.txt" "$d/"
    cp "$out/library.tbd" "$d/"
    (cd "$d" && sha256sum main.o library.tbd > inputs.sha256)
    cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
    if "$linker" -arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -no_adhoc_codesign -syslibroot "$PWD/inputs/minidarwin/sysroot" -L "$lib" "$d/main.o" -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 && package "$d"; then
      printf '%s\t%s\t%s\n' "$version" "$variant" "$(same "$d/payload.tar" "$out/native-classic.tar")" >> "$out/report.tsv"
    else
      printf '%s\t%s\tlink-failed\n' "$version" "$variant" >> "$out/report.tsv"
    fi
  done < <(tail -n +2 "$p/report.tsv")
done < <(jq -r '.[]' <<< "$versions")
cat "$out/report.tsv" | tee -a "$GITHUB_STEP_SUMMARY"
