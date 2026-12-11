#!/usr/bin/env bash
# Reuse original objects and public SDK inputs. No compiler execution.
set -euo pipefail
source scripts/handmade-evidence.sh
linker="$1"
profile=$(nix eval --json --file minimal-build-profiles.nix handmade)
minimum=$(jq -er .deploymentVersion <<< "$profile")
sdk=$(jq -er .sdkVersion <<< "$profile")
unset RC_UUID_SALT
for lane in device simulator; do
  target=$(jq -er ".targets.$lane" <<< "$profile")
  arch=${target%%-*}
  if [ "$lane" = device ]; then
    platform=ios
  else
    platform=ios-simulator
  fi
  handmade_native "$lane" "$REPLICA" "inputs/native-$lane"
  handmade_prepared "$target" "$REPLICA" "inputs/sdk-$lane"
  native="$PWD/inputs/native-$lane"; prepared="$PWD/inputs/sdk-$lane/minidarwin"
  (cd "$native" && sha256sum -c object.sha256 && cd default && sha256sum -c SHA256SUMS)
  test "$(cat "$prepared/status.txt")" = ready
  (cd "$prepared" && sha256sum -c SHA256SUMS)
  d="$PWD/evidence/handmade/$lane"; mkdir -p "$d"
  cp "$native/main.o" "$d/native.o"
  cp "$prepared/main.o" "$d/prepared.o"
  cp "$prepared/provenance.json" "$d/prepared-provenance.json"
  cp "$prepared/libSystem.tbd" "$d/original.tbd"
  mkdir -p "$d/library"
  handmade_align_stub "$native/default/macho.txt" "$prepared/libSystem.tbd" "$d/library/libSystem.tbd"
  (cd "$d" && sha256sum native.o prepared.o original.tbd library/libSystem.tbd prepared-provenance.json > inputs.sha256)
  nix hash path "$prepared/sysroot" > "$d/sysroot.hash"
  for origin in native prepared; do
    modes=(default no-uuid)
    if [ "${LLVM_METADATA_DIAGNOSTIC:-0}" = 1 ]; then modes+=(metadata-only); fi
    for mode in "${modes[@]}"; do
      out="$d/$origin/$mode"; mkdir -p "$out"
      args=(-arch "$arch" -platform_version "$platform" "$minimum" "$sdk" -no_adhoc_codesign -fixup_chains -syslibroot "$prepared/sysroot" -L "$d/library" "$d/$origin.o" -lSystem)
      if [ "$mode" = no-uuid ]; then args+=(-no_uuid); fi
      args+=(-o "$out/handmade-ios")
      printf '%q ' "$linker" "${args[@]}" > "$out/command.txt"
      rc=0
      if [ "${LLVM_METADATA_DIAGNOSTIC:-0}" = 1 ]; then
        (unset CG_DIAGNOSTIC_CONTENT_UUID; if [ "$mode" = default ]; then export CG_DIAGNOSTIC_CONTENT_UUID=1; fi; "$linker" "${args[@]}") > "$out/link.log" 2>&1 || rc=$?
      else
        "$linker" "${args[@]}" > "$out/link.log" 2>&1 || rc=$?
      fi
      echo "$rc" > "$out/link.exit"
      if [ "$rc" = 0 ] && [ -s "$out/handmade-ios" ]; then
        (cd "$out" && sha256sum handmade-ios > SHA256SUMS)
      else cat "$out/link.log"; fi
    done
  done
done
