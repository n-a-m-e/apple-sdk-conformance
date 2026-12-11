#!/usr/bin/env bash
# Probe actual native linker options, preserving original outputs and diagnostics.
set -euo pipefail
source scripts/evidence-common.sh
mkdir -p evidence
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
ld=$(xcrun --find ld)
"$ld" -version_details > evidence/linker.txt 2>&1 || "$ld" -v > evidence/linker.txt 2>&1
"$ld" -help > evidence/linker-help.txt 2>&1 || true
for tool in "$ld" "$(dirname "$ld")/ld-prime" "$(dirname "$ld")/ld-classic"; do
  if [ ! -f "$tool" ]; then continue; fi
  name=$(basename "$tool")
  { strings "$tool" || true; } | grep -Ei '^[-][a-z_]*(version|tool|reproduc|platform)[a-z_]*$|^LD_[A-Z_]*(VERSION|TOOL|BUILD)[A-Z_]*$' | sort -u > "evidence/$name.metadata-option-strings.txt" || true
done
unset RC_UUID_SALT LD_FORCE_LEGACY_VERSION_LOAD_CMDS
for lane in device simulator; do
  if [ "$lane" = device ]; then
    arch=arm64; sdk=iphoneos; platform=ios; run=48716363287; commit=e4a39ff4357ff0f42170c16a48039286d310b676
  else
    arch=x86_64; sdk=iphonesimulator; platform=ios-simulator; run=48721438227; commit=c50754f56c96204e2009382d92775f5418e29540
  fi
  download_pinned_artifact "$run" "$commit" name "modern-native-$REPLICA" "inputs/$lane"
  (cd "inputs/$lane" && shasum -a 256 -c object.sha256 && cd default && shasum -a 256 -c SHA256SUMS)
  root=$(xcrun --sdk "$sdk" --show-sdk-path)
  version=$(xcrun --sdk "$sdk" --show-sdk-version)
  d="$PWD/evidence/$lane"; mkdir -p "$d"
  cp "inputs/$lane/default/payload.tar" "$d/original.tar"
  (cd "$d" && shasum -a 256 original.tar > original.sha256)
  for mode in default modern reproducible no-version-command force-version-command legacy-env no-tool-version no-tool-versions no-build-tool-version no-build-version-tool no-build-version-tools no-build-version no-linker-version no-linker-id sdk-zero classic classic-legacy-env; do
    out="$d/$mode"; mkdir -p "$out"
    sdkver="$version"; extra=(); legacy=0
    case "$mode" in
      modern) extra=(-ld_new);;
      reproducible) extra=(-reproducible);;
      no-version-command) extra=(-no_version_load_command);;
      force-version-command) extra=(-version_load_command);;
      legacy-env) legacy=1;;
      no-tool-version) extra=(-no_tool_version);;
      no-tool-versions) extra=(-no_tool_versions);;
      no-build-tool-version) extra=(-no_build_tool_version);;
      no-build-version-tool) extra=(-no_build_version_tool);;
      no-build-version-tools) extra=(-no_build_version_tools);;
      no-build-version) extra=(-no_build_version);;
      no-linker-version) extra=(-no_linker_version);;
      no-linker-id) extra=(-no_linker_id);;
      sdk-zero) sdkver=0.0;;
      classic) extra=(-ld_classic);;
      classic-legacy-env) extra=(-ld_classic); legacy=1;;
    esac
    cmd=("$ld" -arch "$arch" -platform_version "$platform" 17.0 "$sdkver" -syslibroot "$root" -lSystem -e _main -no_adhoc_codesign -fixup_chains ${extra[@]+"${extra[@]}"} "$PWD/inputs/$lane/main.o" -o "$out/handmade-ios")
    printf '%q ' "${cmd[@]}" > "$out/command.txt"
    rc=0
    (if [ "$legacy" = 1 ]; then export LD_FORCE_LEGACY_VERSION_LOAD_CMDS=1; fi; "${cmd[@]}") > "$out/link.log" 2>&1 || rc=$?
    echo "$rc" > "$out/link.exit"
    if [ "$rc" = 0 ] && [ -s "$out/handmade-ios" ]; then
      (cd "$out" && shasum -a 256 handmade-ios > SHA256SUMS)
      xcrun vtool -show-build "$out/handmade-ios" > "$out/build-version.txt" 2>&1 || true
    else cat "$out/link.log"; fi
  done
done
