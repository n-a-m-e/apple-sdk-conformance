#!/usr/bin/env bash
# Fresh build artifacts only, produced by independent upstream assembly jobs
# in this workflow run. Shared-object controls are separately labelled.
source scripts/handmade-toolchain-common.sh
out=results
reference_route=${REFERENCE_ROUTE:-classic}
linker=$(cat "$out/linker-path.txt"); test -x "$linker"
if [ "$reference_route" = classic ]; then export LD_LIBRARY_PATH="$RUNNER_TEMP/current-cctools/lib:$RUNNER_TEMP/current-cctools/lib64:${LD_LIBRARY_PATH:-}"; fi
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
(cd shared-open-reference && sha256sum -c object.sha256)
test "$sourcehash" = "$(jq -er .hash shared-open-reference/reference-source.json)"
(cd native && sha256sum -c object.sha256)
cp native/main.o "$out/native.o"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "native/$reference_route/macho.txt")
compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "native/$reference_route/macho.txt")
printf 'candidate\tstage\tclassification\tstatus\tobject-vs-native\n' > "$out/report.tsv"
shopt -s nullglob
for src in fresh/*; do
  id=$(basename "$src"); id=${id%--$TARGET-$REPLICA}
  d="$out/fresh/$id"; mkdir -p "$d"
  case "$id" in
    retarget-*) prof="$src/handmade-profile.json"; obj="$src/main.o"; appmeta="$src/application.json";;
    research-*) prof="$src/profile.json"; obj="$src/main.o"; appmeta="$src/application.json";;
    linux-minimal-*) prof="$src/handmade-profile.json"; obj="$src/handmade-c/main.o"; appmeta="$src/handmade-c/source-prefetch.json";;
    *) continue;;
  esac
  if [ ! -f "$prof" ] || [ ! -f "$appmeta" ]; then
    printf '%s\tassembly\tblocked\tmissing-build-evidence\t-\n' "$id" >> "$out/report.tsv"; continue
  fi
  cmp "$prof" "$out/profile.json"
  test "$(jq -er .hash "$appmeta")" = "$sourcehash"
  classification=fresh-candidate-object
  if [ ! -f "$obj" ]; then
    if [[ "$id" = research-* ]] && [ -f "$src/stubs/libSystem.tbd" ] && [ ! -f "$src/compile.exit" ]; then
      obj=shared-open-reference/main.o; classification=shared-object-linker-control
    else
      printf '%s\tcompile\tblocked\tcompile-failed-or-no-object\t-\n' "$id" >> "$out/report.tsv"; continue
    fi
  fi
  # Hash the source identity and input evidence, excluding host-specific paths
  # and timestamps. Existing source manifests and generated header/sysroot
  # hashes are preserved; no older SDK object is substituted.
  if [ "$classification" = fresh-candidate-object ]; then
    manifest="$src/object.sha256"
    if [[ "$id" = linux-minimal-* ]]; then manifest="$src/handmade-c/object.sha256"; fi
    if [ ! -f "$manifest" ] || [ "$(sha256sum "$obj" | cut -d' ' -f1)" != "$(head -n1 "$manifest" | cut -d' ' -f1)" ]; then
      printf '%s\tcompile\tblocked\tmissing-or-invalid-object-manifest\t-\n' "$id" >> "$out/report.tsv"; continue
    fi
  fi
  cp "$obj" "$d/main.o"
  objmatch=$(same "$d/main.o" native/main.o)
  for f in source.json source.txt source-tree.txt inputs.sha256 original-sdk-hash.txt sdk-hash.txt sdk-source.json candidate.json release.txt release-asset.json oss-revisions.txt package.txt compiler.txt tools.txt mode.txt upstream-stub.sha256 header-tree-hash.txt base-header-tree-hash.txt retargeted-dependencies-hash.txt; do
    if [ -f "$src/$f" ]; then cp "$src/$f" "$d/$f"; fi
  done
  # Source/SDK JSON store paths are content-addressed for the pinned Nix inputs.
  (cd "$d" && find . -maxdepth 1 -type f -print0 | sort -z | xargs -0 sha256sum > /tmp/clean-inputs-$REPLICA; cp /tmp/clean-inputs-$REPLICA provenance.sha256)
  if [ "$id" = retarget-ravynos ] && [ -f "$src/original.dylib" ]; then
    # Use the upstream TAPI converter on the complete candidate library.
    # It must not derive its export list from Handmade C or the Apple reference.
    tapi="$RUNNER_TEMP/current-cctools/bin/tapi"
    if [ -f "$out/tapi-path.txt" ]; then tapi=$(cat "$out/tapi-path.txt"); fi
    if [ -x "$tapi" ]; then
      sha256sum "$src/original.dylib" | cut -d' ' -f1 > "$d/original-library-hash.txt"
      if "$tapi" stubify -filetype tbd-v4 -o "$src/stubified-original.tbd" "$src/original.dylib" > "$d/stubify.log" 2>&1; then
        sed -E '/targets:|platform:/ {s/x86_64-macos/x86_64-ios-simulator/g; s/arm64-macos/arm64-ios/g; s/platform:[[:space:]]*macosx?$/platform: ios/;}' "$src/stubified-original.tbd" > "$src/stubified-retargeted.tbd"
        echo "RavynOS TAPI v4 metadata (original and retargeted):"
        for t in "$src/stubified-original.tbd" "$src/stubified-retargeted.tbd"; do grep -E '^(---|targets:|platform:|install-name:|current-version:|compatibility-version:)' "$t" || true; done
        cp "$src/stubified-original.tbd" "$d/"
        cp "$src/stubified-retargeted.tbd" "$d/"
      else cat "$d/stubify.log"; fi
    fi
  fi
  candidates=()
  case "$id" in
    retarget-*)
      for f in original.tbd retargeted.tbd apple-aligned.tbd corrected-executable-export/libSystem.tbd original.dylib retargeted.dylib apple-aligned.dylib stubified-original.tbd stubified-retargeted.tbd; do [ ! -f "$src/$f" ] || candidates+=("$f"); done;;
    research-*)
      for f in stubs/libSystem.tbd retargeted/libSystem.tbd; do [ ! -f "$src/$f" ] || candidates+=("$f"); done;;
    linux-minimal-*)
      for f in classic-original.tbd classic-retargeted.tbd; do [ ! -f "$src/$f" ] || candidates+=("$f"); done;;
  esac
  if [ "${#candidates[@]}" = 0 ]; then
    printf '%s\theader-only\t%s\tno-own-library\t%s\n' "$id" "$classification" "$objmatch" >> "$out/report.tsv"; continue
  fi
  for f in "${candidates[@]}"; do
    stage=${f//\//-}; root=()
    if [[ "$f" = original.tbd && -f "$src/original-libs.tar" ]]; then
      mkdir -p "$d/original-root"; tar -xf "$src/original-libs.tar" -C "$d/original-root"; root=(-syslibroot "$PWD/$d/original-root")
    elif [ -f "$src/retargeted-libs.tar" ]; then
      mkdir -p "$d/retargeted-root"; tar -xf "$src/retargeted-libs.tar" -C "$d/retargeted-root"; root=(-syslibroot "$PWD/$d/retargeted-root")
    fi
    for alignment in unchanged metadata-aligned; do
      [[ "$f" != *.dylib || "$alignment" = unchanged ]] || continue
      v="$stage-$alignment"; dest="$d/$v"; mkdir -p "$dest/handmade-ios.app"
      lib=libSystem.tbd; [[ "$f" != *.dylib ]] || lib=libSystem.dylib
      if [ "$alignment" = metadata-aligned ]; then
        if ! python3 scripts/align-libsystem-version.py "$src/$f" "$dest/$lib" "$current" "$compat" > "$dest/metadata.log" 2>&1; then
          cat "$dest/metadata.log"
          printf '%s\t%s\t%s\tmetadata-failed\t%s\n' "$id" "$v" "$classification" "$objmatch" >> "$out/report.tsv"; continue
        fi
      else cp "$src/$f" "$dest/$lib"; fi
      cp "$d/main.o" "$dest/main.o"
      cp "$app/handmade-ios.app/Info.plist" "$dest/handmade-ios.app/"
      if [ "${#root[@]}" = 0 ]; then echo none > "$dest/sysroot.hash"; else nix hash path "${root[1]}" > "$dest/sysroot.hash"; fi
      if [[ "$f" = stubified-* ]]; then
        cp "$d/original-library-hash.txt" "$dest/"
        (cd "$dest" && sha256sum main.o "$lib" sysroot.hash original-library-hash.txt > inputs.sha256)
      else
        (cd "$dest" && sha256sum main.o "$lib" sysroot.hash > inputs.sha256)
      fi
      if "$linker" -arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -no_adhoc_codesign "${root[@]}" -L "$dest" "$dest/main.o" -lSystem -o "$dest/handmade-ios.app/handmade-ios" > "$dest/link.log" 2>&1 && "$objdump" --macho --private-headers "$dest/handmade-ios.app/handmade-ios" > "$dest/macho.txt" && grep -Eq 'MH_EXECUTE|[[:space:]]EXECUTE[[:space:]]' "$dest/macho.txt" && package "$dest"; then
        diagnose "$dest"; status=$(same "$dest/payload.tar" "native/$reference_route/payload.tar")
      else status=link-failed; rm -f "$dest/payload.tar" "$dest/SHA256SUMS"; head -n 10 "$dest/link.log"; fi
      printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$v" "$classification" "$status" "$objmatch" >> "$out/report.tsv"
    done
  done
done
cat "$out/report.tsv" | tee -a "$GITHUB_STEP_SUMMARY"
