#!/usr/bin/env bash
# Change only input path/time, explicit context salt and supported thread controls.
set -euo pipefail
source scripts/evidence-common.sh
mkdir -p evidence
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
linker=$(xcrun --find ld)
"$linker" -version_details > evidence/linker.txt 2>&1 || "$linker" -v > evidence/linker.txt 2>&1
"$linker" -help > evidence/linker-help.txt 2>&1 || true
sysctl -n hw.logicalcpu > evidence/logicalcpu.txt
root=$(xcrun --sdk iphonesimulator --show-sdk-path)
version=$(xcrun --sdk iphonesimulator --show-sdk-version)
download_pinned_artifact 48731075523 dc034e714f3ebe190c22b6ecda6beea232f4d8e6 name "native-uuid-linkedit-$REPLICA" native
for n in 462 463 464; do
  original="native/x86_64-ios-simulator/symbols$n"
  out="evidence/symbols$n"; mkdir -p "$out" "$out/alternate"
  test "$(sed -n '4p' "$original/profile.txt")" = "$version"
  (cd "$original/default" && shasum -a 256 -c SHA256SUMS)
  cp "$original/default/fixture" "$out/original"
  cp "$original/main.o" "$out/main.o"
  cp "$original/main.o" "$out/alternate/renamed.o"
  cmp "$out/main.o" "$out/alternate/renamed.o"
  touch -t 200001010000 "$out/main.o"
  touch -t 202001010000 "$out/alternate/renamed.o"
  shasum -a 256 "$out/main.o" > "$out/object.sha256"
  common=(-arch x86_64 -platform_version ios-simulator 17.0 "$version" -syslibroot "$root" -lSystem -e _main -no_adhoc_codesign)
  for mode in default repeat alternate timestamp saltA saltB threads1 threads2 threads4; do
    d="$out/$mode"; mkdir -p "$d"
    obj="$out/main.o"
    unset RC_UUID_SALT
    case "$mode" in
      alternate) obj="$out/alternate/renamed.o";;
      timestamp) touch -t 201001010000 "$obj";;
      saltA) export RC_UUID_SALT=uuid-control-A;;
      saltB) export RC_UUID_SALT=uuid-control-B;;
      threads*) ;;
    esac
    rc=0
    cmd=("$linker" "${common[@]}")
    case "$mode" in threads*) cmd+=(-threads "${mode#threads}");; esac
    "${cmd[@]}" "$obj" -o "$d/fixture" > "$d/link.log" 2>&1 || rc=$?
    echo "$rc" > "$d/link.exit"
    if [ "$rc" = 0 ]; then
      (cd "$d" && shasum -a 256 fixture > SHA256SUMS)
    else
      cat "$d/link.log"
      case "$mode" in threads*) ;; *) exit "$rc";; esac
    fi
  done
done
