#!/usr/bin/env bash
# Diagnostic linker-only controls. Apple SDK stays on the macOS runner.
set -euo pipefail
source scripts/evidence-common.sh
linker="$1"
profile=$(nix eval --json --file minimal-build-profiles.nix handmade)
minimum=$(jq -er .deploymentVersion <<< "$profile")
sdk=$(jq -er .sdkVersion <<< "$profile")
unset RC_UUID_SALT LD_FORCE_LEGACY_VERSION_LOAD_CMDS
printf '%s\n' "$profile" > evidence/profile.json
uname -a > evidence/host.txt
printf '%s\n' "$HANDMADE_METADATA_ROUTE" > evidence/route.txt
if [ "$HANDMADE_METADATA_ROUTE" = shared-mold ]; then
  test "$(uname -s)" = Darwin
  nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
  bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
  xcodebuild -version > evidence/xcode.txt
fi
for lane in device simulator; do
  target=$(jq -er ".targets.$lane" <<< "$profile"); arch=${target%%-*}
  if [ "$lane" = device ]; then
    platform=ios; sdkname=iphoneos; run=48716363287; commit=e4a39ff4357ff0f42170c16a48039286d310b676
  else
    platform=ios-simulator; sdkname=iphonesimulator; run=48721438227; commit=c50754f56c96204e2009382d92775f5418e29540
  fi
  d="$PWD/evidence/handmade/$lane"; mkdir -p "$d"
  if [ "$HANDMADE_METADATA_ROUTE" = shared-mold ]; then
    download_pinned_artifact "$run" "$commit" name "modern-native-$REPLICA" "inputs/native-$lane"
    native="$PWD/inputs/native-$lane"
    (cd "$native" && sha256sum -c object.sha256)
    cp "$native/main.o" "$d/main.o"
    root=$(xcrun --sdk "$sdkname" --show-sdk-path)
    test "$(xcrun --sdk "$sdkname" --show-sdk-version)" = "$sdk"
    xcrun --sdk "$sdkname" --show-sdk-build-version > "$d/sdk-build.txt"
    lib=()
    modes=(default no-uuid)
  else
    test "$(uname -s)" = Linux
    download_pinned_artifact 48550211021 f88000286d5e81fb15c8dac8ee1765d3c2fec4c5 name "sdk-inputs-$target-$REPLICA" "inputs/sdk-$lane"
    prepared="$PWD/inputs/sdk-$lane/minidarwin"
    test "$(cat "$prepared/status.txt")" = ready
    (cd "$prepared" && sha256sum -c SHA256SUMS)
    cp "$prepared/main.o" "$d/main.o"
    root="$prepared/sysroot"
    nix hash path "$root" > "$d/sysroot.hash"
    # Use both original and previously aligned public stub inputs, record separately.
    download_pinned_artifact 48787926167 fdc4d7567f3d9b2e53fd8ad0405afe09fb0bf232 name "handmade-mold-$REPLICA" "inputs/previous-$lane"
    previous="$PWD/inputs/previous-$lane/handmade/$lane"
    (cd "$previous" && sha256sum -c inputs.sha256)
    cmp "$previous/prepared.o" "$d/main.o"
    mkdir -p "$d/library"; cp "$previous/library/libSystem.tbd" "$d/library/"
    (cd "$d" && sha256sum library/libSystem.tbd > stub.sha256)
    lib=(-L "$d/library")
    modes=(default legacy-env legacy-env-original-stub)
  fi
  (cd "$d" && sha256sum main.o > object.sha256)
  for mode in "${modes[@]}"; do
    out="$d/$mode"; mkdir -p "$out"
    extra=(); legacy=0; search=(${lib[@]+"${lib[@]}"})
    case "$mode" in
      no-uuid) extra=(-no_uuid);;
      legacy-env) legacy=1;;
      legacy-env-original-stub) legacy=1; search=(-L "$prepared");;
    esac
    cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdk" -no_adhoc_codesign -fixup_chains -syslibroot "$root" ${search[@]+"${search[@]}"} "$d/main.o" -lSystem ${extra[@]+"${extra[@]}"} -o "$out/handmade-ios")
    printf '%q ' "${cmd[@]}" > "$out/command.txt"
    rc=0; (if [ "$legacy" = 1 ]; then export LD_FORCE_LEGACY_VERSION_LOAD_CMDS=1; fi; "${cmd[@]}") > "$out/link.log" 2>&1 || rc=$?
    echo "$rc" > "$out/link.exit"
    if [ "$rc" = 0 ] && [ -s "$out/handmade-ios" ]; then
      (cd "$out" && sha256sum handmade-ios > SHA256SUMS)
    else cat "$out/link.log"; fi
  done
done
