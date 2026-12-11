#!/usr/bin/env bash
# Focused fresh source experiment. Keep honest linker identity and original outputs.
source scripts/handmade-toolchain-common.sh
out=evidence
mkdir -p "$out"
printf '%s\n' "$profile" > "$out/profile.json"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
{ uname -a; echo "image=${ImageOS:-unknown}/${ImageVersion:-unknown}"; } > "$out/host.txt"
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
if [ "$MODE" = native ]; then
  sdkname=iphoneos; if [ "$lane" = simulator ]; then sdkname=iphonesimulator; fi
  nix eval --json --file xcode-policy.nix toolchain > "$out/xcode-policy.json"
  bash scripts/select-official-xcode.sh "$out/xcode-policy.json" "$sdkname" strict
  xcodebuild -version > "$out/xcode.txt"
  sdk=$(xcrun --sdk "$sdkname" --show-sdk-path)
  test "$(xcrun --sdk "$sdkname" --show-sdk-version)" = "$sdkversion"
  xcrun --sdk "$sdkname" --show-sdk-build-version > "$out/sdk-build.txt"
  cc=$(xcrun --sdk "$sdkname" --find clang)
  "$cc" --version > "$out/compiler.txt"
  xcrun ld -v > "$out/linker.txt" 2>&1 || true
  test -s "$out/linker.txt"
  "$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" -c "$app/main.c" -o "$out/main.o"
  (cd "$out" && sha256sum main.o > object.sha256)
  d="$out/default"; mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  # Same native driver invocation as the historical strict reference.
  "$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" "${unsigned[@]}" "$app/main.c" -o "$d/handmade-ios.app/handmade-ios"
  package "$d"; diagnose "$d"
  # Vary exactly one dimension of the output path or UUID option per probe.
  printf 'probe\tstatus\n' > "$out/probes.tsv"
  # Compile a second upstream-source object with only the optimization level varied.
  "$cc" -target "$TARGET" -isysroot "$sdk" "${flags[@]}" -O2 -c "$app/main.c" -o "$out/optimized-probe.o"
  (cd "$out" && sha256sum optimized-probe.o > optimized-probe.sha256)
  for variant in same-path repeat-path other-directory other-leaf no-uuid random-uuid headerpad-large headerpad-small optimized-object optimized-repeat; do
    p="$out/probes/$variant"; mkdir -p "$p"
    dest="$out/probes/same-path/handmade-ios"; extra=()
    object="$out/main.o"
    case "$variant" in
      other-directory) dest="$p/handmade-ios";;
      other-leaf) dest="$out/probes/same-path/handmade-other";;
      no-uuid) dest="$p/handmade-ios"; extra=(-Wl,-no_uuid);;
      random-uuid) dest="$p/handmade-ios"; extra=(-Wl,-random_uuid);;
      headerpad-large) dest="$p/handmade-ios"; extra=(-Wl,-headerpad,5000);;
      headerpad-small) dest="$p/handmade-ios"; extra=(-Wl,-headerpad,100);;
      optimized-object|optimized-repeat) dest="$p/handmade-ios"; object="$out/optimized-probe.o";;
    esac
    if "$cc" -target "$TARGET" -isysroot "$sdk" "${unsigned[@]}" "${extra[@]}" "$object" -o "$dest" > "$p/link.log" 2>&1; then
      cp "$dest" "$p/output"
      "$objdump" --macho --private-headers "$p/output" > "$p/macho.txt"
      (cd "$p" && sha256sum output > output.sha256)
      printf '%s\tsuccess\n' "$variant" >> "$out/probes.tsv"
    else
      printf '%s\tfailed\n' "$variant" >> "$out/probes.tsv"
      cat "$p/link.log"
    fi
  done
  cat "$out/probes.tsv"
else
  # The native output is evidence, not an SDK or an object used for linking.
  (cd native/default && sha256sum -c SHA256SUMS)
  sha256sum native/default/payload.tar | cut -d' ' -f1 > "$out/reference.sha256"
  test "$sourcehash" = "$(cat native/source-hash.txt)"
  cmp "$out/profile.json" native/profile.json
  candidate=${CANDIDATE_SDK:-minidarwin}
  case "$candidate:$lane" in
    minidarwin:*) ;;
    isim:simulator) ;;
    scalino:simulator|scalino:device|puredarwin:simulator|puredarwin:device) ;;
    *) echo "Unsupported fresh candidate/target: $candidate:$lane"; exit 2;;
  esac
  printf '%s\n' "$candidate" > "$out/candidate-sdk.txt"
  if [[ "$candidate" = scalino || "$candidate" = puredarwin ]]; then
    # Delegate to the existing pinned Nix SDK assembler; its environment
    # output is scoped to this worker and never taken from a reference.
    export SDK_SOURCE
    SDK_SOURCE=$(nix eval --raw --file sdks.nix "candidates.$candidate.source")
    EVIDENCE="$PWD/$out" GITHUB_ENV="$PWD/$out/assembled-env.txt" bash scripts/prepare-retarget-adapter.sh "$candidate"
    root=$(sed -n 's/^SYSROOT=//p' "$out/assembled-env.txt")
    test -d "$root"
    jq -n --arg source "$SDK_SOURCE" --arg root "$root" --arg narHash "$(nix hash path "$root")" '{source:$source,original:$root,narHash:$narHash,method:"pinned-nix-sysroot"}' > "$out/release.json"
    jq -n --arg original "$root" '{original:$original}' > "$out/release.json.sdk.json"
  else
    bash scripts/resolve-prepared-sdk.sh "$candidate" "$arch" "$out/release.json"
    root=$(jq -er .original "$out/release.json.sdk.json")
  fi
  nix hash path "$root" > "$out/original-sdk.hash"
  version=${LLVM_VERSION:-23}
  case "$version" in 18|19|20|21|22|23) ;; *) exit 2;; esac
  cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_${version}.clang-unwrapped")/bin/clang"
  printf '%s\n' "$version" > "$out/llvm-version.txt"
  "$cc" --version > "$out/compiler.txt"
  "$cc" -target "$TARGET" -isysroot "$root" "${flags[@]}" "${metadata[@]}" -c "$app/main.c" -o "$out/main.o" > "$out/compile.log" 2>&1 || { cat "$out/compile.log"; exit 1; }
  (cd "$out" && sha256sum main.o > object.sha256)
  echo "Fresh object versus native: $(same "$out/main.o" native/main.o)"
  # iSim already declares x86_64 iOS simulator; retain its original target.
  if [ "$candidate" = minidarwin ]; then
    root=$(jq -er .retargeted "$out/release.json.sdk.json")
  else
    root=$(jq -er .original "$out/release.json.sdk.json")
  fi
  nix hash path "$root" > "$out/retargeted-sdk.hash"
  mkdir -p "$out/library"
  stub=""
  for f in "$root/usr/lib/libSystem.tbd" "$root/usr/lib/libSystem.B.tbd" "$root/lib/libSystem.tbd"; do
    if [ -f "$f" ] && grep -q 'tbd-version:' "$f"; then stub="$f"; break; fi
  done
  test -n "$stub"
  if [[ "$candidate" = scalino || "$candidate" = puredarwin ]]; then
    cp -L "$stub" "$out/original-candidate.tbd"
    # Same target-declaration adaptation as the existing retarget adapter.
    sed -E '/targets:|platform:/ {s/x86_64-macos/x86_64-ios-simulator/g; s/arm64-macos/arm64-ios/g; s/, riscv64-macos//g; s/platform:[[:space:]]*macosx?$/platform: ios/;}' "$out/original-candidate.tbd" > "$out/original-retargeted.tbd"
    diff -u "$out/original-candidate.tbd" "$out/original-retargeted.tbd" > "$out/retarget.diff" || test "$?" = 1
  else
    cp -L "$stub" "$out/original-retargeted.tbd"
  fi
  current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' native/default/macho.txt)
  compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' native/default/macho.txt)
  python3 scripts/align-libsystem-version.py "$out/original-retargeted.tbd" "$out/library/libSystem.tbd" "$current" "$compat"
  (cd "$out" && sha256sum main.o original-retargeted.tbd library/libSystem.tbd original-sdk.hash retargeted-sdk.hash > inputs.sha256)
  test -n "$SHARED_LLVM_PATH"
  linker="$SHARED_LLVM_PATH/bin/ld64.lld"
  printf '%s\n' "$SHARED_LLVM_PATH" > "$out/shared-linker-store-path.txt"
  "$linker" --version > "$out/linker.txt"
  sha256sum "$linker" | cut -d' ' -f1 > "$out/linker.sha256"
  source scripts/modern-layout-environment.sh
  env | grep '^CG_' | sort > "$out/experimental-switches.txt"
  # LLVM18 does not enable chained fixups by default. Make the intended modern
  # route explicit; never fabricate the lazy binder or remove real exports.
  printf "%s\n" -Wl,-fixup_chains > "$out/link-mode.txt"
  d="$out/default"; mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  "$cc" -target "$TARGET" --ld-path="$linker" -nostdlib -isysroot "$root" "${unsigned[@]}" -Wl,-fixup_chains "-Wl,-platform_version,$platform,$deployment,$sdkversion" -L "$out/library" "$out/main.o" -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 || { cat "$d/link.log"; exit 1; }
  package "$d"; diagnose "$d"
  echo "Fresh payload versus native: $(same "$d/payload.tar" native/default/payload.tar)"
  if [ "${SIMULATOR_LAYOUT_PROBES:-0}" = 1 ]; then
    test "$lane" = simulator
    for pad in 40 50 60; do
      d="$out/pad$pad"; mkdir -p "$d/handmade-ios.app"
      cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
      printf '%s\n' "-Wl,-headerpad,$pad" > "$d/options.txt"
      "$cc" -target "$TARGET" --ld-path="$linker" -nostdlib -isysroot "$root" "${unsigned[@]}" -Wl,-fixup_chains "-Wl,-headerpad,$pad" "-Wl,-platform_version,$platform,$deployment,$sdkversion" -L "$out/library" "$out/main.o" -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 || { cat "$d/link.log"; exit 1; }
      package "$d"; diagnose "$d"
      echo "Fresh simulator headerpad $pad versus native: $(same "$d/payload.tar" native/default/payload.tar)"
    done
  fi
fi
