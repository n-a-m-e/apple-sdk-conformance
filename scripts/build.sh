#!/usr/bin/env bash
set -euo pipefail
umask 022
source scripts/dependencies.sh
mkdir -p evidence
printf '%s\n' "$CASE_JSON" > evidence/case.json
printf '%s\n' "$GITHUB_SHA" > evidence/commit.txt
printf '%s\n' "$GITHUB_RUN_ID" > evidence/run.txt
{ uname -srm; printf 'image=%s/%s\n' "${ImageOS:-unknown}" "${ImageVersion:-unknown}"; if [ "$(uname -s)" = Darwin ]; then sw_vers; fi; } > evidence/host.txt
stage=setup
trap 'rc=$?; if [ "$rc" != 0 ]; then printf "%s\n" "$stage" > evidence/failure-stage.txt; fi' EXIT
sdk=$(jq -er .sdk <<< "$CASE_JSON"); target=$(jq -er .target <<< "$CASE_JSON"); linker=$(jq -er .linker <<< "$CASE_JSON"); app=$(jq -er .app <<< "$CASE_JSON")
compiler=$(jq -er .compiler <<< "$CASE_JSON")
triple=$(jq -er .triple <<< "$CASE_JSON"); arch=${triple%%-*}
registry_json apps "$app" > evidence/app.json
registry_json linkers "$linker" > evidence/linker.json
registry_json compilers "$compiler" > evidence/compiler-definition.json
registry_json sdks "$sdk" > evidence/sdk.json
nix eval --json --file minimal-build-profiles.nix handmade > evidence/profile.json
min=$(jq -er .deploymentVersion evidence/profile.json); ver=$(jq -er .sdkVersion evidence/profile.json)
leaf=$(jq -er .leaf evidence/app.json)
appkind=$(jq -er .kind evidence/app.json)
bundle=$(jq -r .bundle evidence/app.json)
platform=ios; sdkname=iphoneos
if [ "$target" = simulator ]; then platform=ios-simulator; sdkname=iphonesimulator; fi
kind=$(jq -er .kind evidence/linker.json)
stage=sdk
if [ "$sdk" = apple ]; then
  nix eval --json --file xcode-policy.nix > evidence/xcode-policy.json
  bash scripts/select-official-xcode.sh evidence/xcode-policy.json "$sdkname"
  original=$(xcrun --sdk "$sdkname" --show-sdk-path); root="$original"; compiled="$original"
  xcodebuild -version > evidence/xcode.txt
  xcrun --sdk "$sdkname" --show-sdk-build-version > evidence/sdk-build.txt
else
  export SDK_ID="$sdk" SDK_TARGET="$target"
  original=$(dependency_package "sdk-original-$sdk-$target" "sdk-$sdk-$target-original")
  compiled=$(dependency_package "sdk-compiled-$sdk-$target" "sdk-$sdk-$target-compiled")
  root=$(dependency_package "sdk-linked-$sdk-$target" "sdk-$sdk-$target-linked")
  nix hash path "$compiled" > evidence/sdk-compiled.hash
  nix hash path "$original" > evidence/sdk-original.hash
  nix hash path "$root" > evidence/sdk-linked.hash
fi
stage=compiler
case "$(jq -er .kind evidence/compiler-definition.json)" in
  xcrun) cc=$(xcrun --sdk "$sdkname" --find clang); extra_compile=();;
  nix)
    export COMPILER_ID="$compiler"
    cc="$(dependency_package "compiler-$compiler" "$compiler")/bin/clang"
    mapfile -t extra_compile < <(jq -r '.metadataFlags[]' evidence/profile.json);;
  *) echo "Unsupported compiler adapter" >&2; exit 2;;
esac
"$cc" --version > evidence/compiler.txt
sha256sum "$cc" | awk '{print $1}' > evidence/compiler.sha256
stage=source
if [ "$appkind" = asm ]; then
  src="tests/minimal-$arch.s"; flags=(); extra_compile=()
else
  nix flake prefetch --json "$(jq -er .source evidence/app.json)" > evidence/source.json
  srcroot=$(jq -er .storePath evidence/source.json)
  # Reprotest varies the working/source path, but never the pinned input bytes.
  # This is the ordinary build pipeline with a diagnostic fixture location.
  if [ "${CONFORMANCE_REPROTEST:-0}" = 1 ]; then
    test "$app" = handmade
    test "$(jq -er .alignment <<< "$CASE_JSON")" = original
    cmp "$srcroot/$(jq -er .file evidence/app.json)" "$PWD/upstream/$(jq -er .file evidence/app.json)"
    cmp "$srcroot/$(jq -er .plist evidence/app.json)" "$PWD/upstream/$(jq -er .plist evidence/app.json)"
    srcroot="$PWD/upstream"
  fi
  src="$srcroot/$(jq -er .file evidence/app.json)"
  flags=(); while IFS= read -r flag; do flags+=("$flag"); done < <(jq -r '.flags[]' evidence/app.json)
fi
sha256sum "$src" | awk '{print $1}' > evidence/source.sha256
stage=compile
"$cc" -target "$triple" -isysroot "$compiled" ${flags[@]+"${flags[@]}"} ${extra_compile[@]+"${extra_compile[@]}"} -c "$src" -o evidence/main.o
stage=linker
if [ "$kind" = native ]; then ld=$(xcrun --find ld)
else
  export LINKER_ID="$linker"
  package=$(dependency_package "linker-$linker" "$linker")
  case "$kind" in mold) ld="$package/bin/ld64.mold";; lld) ld="$package/bin/ld64.lld";; cctools) ld=$(find -L "$package/bin" -type f -name '*-ld' -print -quit);; esac
  printf '%s\n' "$package" > evidence/linker-package.txt
  if [ "$kind" = mold ]; then cp -a "$package/share/mold-evidence" evidence/package-evidence; fi
fi
{ "$ld" --version || "$ld" -v || true; } > evidence/linker-version.txt 2>&1
sha256sum "$ld" | awk '{print $1}' > evidence/linker.sha256
stage=alignment
extra_link=()
if [ "$(jq -r .alignment <<< "$CASE_JSON")" = aligned ]; then
  ref=$(jq -er .ref <<< "$CASE_JSON")
  for r in 1 2; do
    shard=$(jq -er --arg id "$ref" '.shards[] | select(.caseIds | index($id)) | .id' plan.json)
    d="references/shard-$GITHUB_RUN_ATTEMPT-$shard-$r/result-$ref-$r"
    test "$(cat "$d/status.txt")" = complete
    test "$(cat "$d/worker.exit")" = 0
    cmp "$d/identity.json" run.json
    (cd "$d" && sha256sum --strict -c SHA256SUMS)
    if [ "$r" = 1 ]; then first="$d"; else second="$d"; fi
  done
  cmp "$first/payload.tar" "$second/payload.tar"
  macho="$first/macho.txt"
  current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "$macho")
  compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "$macho")
  stub=""
  for path in "$root/usr/lib/libSystem.tbd" "$root/usr/lib/libSystem.B.tbd" "$root/lib/libSystem.tbd"; do
    if [ -f "$path" ]; then stub="$path"; break; fi
  done
  test -n "$stub"
  mkdir -p evidence/library
  python3 scripts/align-libsystem-version.py "$stub" evidence/library/libSystem.tbd "$current" "$compat"
  sha256sum evidence/library/libSystem.tbd | awk '{print $1}' > evidence/aligned-stub.sha256
  extra_link=(-L "$PWD/evidence/library")
fi
stage=link
unset RC_UUID_SALT LD_FORCE_LEGACY_VERSION_LOAD_CMDS
mkdir -p payload
if [ "$bundle" = true ]; then
  entry=$(jq -er .bundleName evidence/app.json)
  mkdir -p "payload/$entry"
  python3 scripts/prepare-bundle.py evidence/app.json "$srcroot" "payload/$entry" evidence/bundle-inputs.json
  exe="payload/$entry/$leaf"
else entry="$leaf"; exe="payload/$leaf"; fi
source scripts/linker-environment.sh
if [ "$kind" = native ]; then
  nativeflag=-ld_new; if [ "$linker" = apple-classic ]; then nativeflag=-ld_classic; fi
  frameworks=()
  framework=$(jq -r '.framework // ""' evidence/app.json)
  if [ -n "$framework" ]; then frameworks=(-framework "$framework"); fi
  cmd=("$cc" -target "$triple" -isysroot "$original" -Wl,"$nativeflag" -Wl,-no_adhoc_codesign evidence/main.o ${frameworks[@]+"${frameworks[@]}"} -o "$exe")
else
  fixups=()
  if [ "$kind" != cctools ]; then fixups=(-fixup_chains); fi
  cmd=("$ld" -arch "$arch" -platform_version "$platform" "$min" "$ver" -no_adhoc_codesign ${fixups[@]+"${fixups[@]}"} -syslibroot "$root" ${extra_link[@]+"${extra_link[@]}"} evidence/main.o -lSystem -o "$exe")
fi
printf '%q ' "${cmd[@]}" > evidence/link-command.txt
"${cmd[@]}"
stage=package
chmod 755 "$exe"
if [ "$bundle" = true ]; then chmod 644 "payload/$entry/Info.plist"; fi
inspect=$(dependency_package inspection-llvm inspection-llvm)
"$inspect/bin/llvm-objdump" --macho --private-headers "$exe" > evidence/macho.txt
! grep -q LC_CODE_SIGNATURE evidence/macho.txt
if [ "$target" = simulator ]; then grep -Eiq 'IOSSIMULATOR|iOS Simulator|platform[[:space:]]+7' evidence/macho.txt
else grep -Eiq 'platform[[:space:]]+(IOS|2)([[:space:]]|$)' evidence/macho.txt; fi
bash scripts/package-canonical-app.sh "payload/$entry" evidence/payload.tar
cp "$exe" evidence/executable
echo complete > evidence/status.txt
