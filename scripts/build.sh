#!/usr/bin/env bash
set -euo pipefail
umask 022
source scripts/dependencies.sh
mkdir -p evidence
printf '%s\n' "$CASE_JSON" > evidence/case.json
{ uname -srm; printf 'image=%s/%s\n' "${ImageOS:-unknown}" "${ImageVersion:-unknown}"; if [ "$(uname -s)" = Darwin ]; then sw_vers; fi; } > evidence/host.txt
stage=setup
zig_cache=""
trap 'rc=$?; if [ -n "$zig_cache" ]; then rm -rf "$zig_cache"; fi; if [ "$rc" != 0 ]; then
  case "$stage" in
    compile) rm -f evidence/main.o ;;
    package) rm -f evidence/payload.tar ;;
  esac
  printf "%s\n" "$stage" > evidence/failure-stage.txt
fi' EXIT
sdk=$(jq -er .sdk <<< "$CASE_JSON"); target=$(jq -er .target <<< "$CASE_JSON"); linker=$(jq -er .linker <<< "$CASE_JSON");
compiler=$(jq -er .compiler <<< "$CASE_JSON")
triple=$(jq -er .triple <<< "$CASE_JSON"); arch=${triple%%-*}
jq -e .appDefinition <<< "$CASE_JSON" > evidence/app.json
jq -e .linkerDefinition <<< "$CASE_JSON" > evidence/linker.json
jq -e .compilerDefinition <<< "$CASE_JSON" > evidence/compiler-definition.json
jq -e .sdkDefinition <<< "$CASE_JSON" > evidence/sdk.json
jq -e .profile <<< "$CASE_JSON" > evidence/profile.json
min=$(jq -er .deploymentVersion evidence/profile.json); ver=$(jq -er .sdkVersion evidence/profile.json)
leaf=$(jq -er .leaf evidence/app.json)
appkind=$(jq -er .kind evidence/app.json)
bundle=$(jq -r .bundle evidence/app.json)
platform=ios; sdkname=iphoneos
if [[ "$target" == simulator* ]]; then platform=ios-simulator; sdkname=iphonesimulator; fi
kind=$(jq -er .kind evidence/linker.json)
stage=sdk
if [ "$sdk" = apple ]; then
  nix eval --json --file xcode-policy.nix > evidence/xcode-policy.json
  bash scripts/select-official-xcode.sh evidence/xcode-policy.json "$sdkname"
  root=$(xcrun --sdk "$sdkname" --show-sdk-path)
  xcodebuild -version > evidence/xcode.txt
  xcrun --sdk "$sdkname" --show-sdk-build-version > evidence/sdk-build.txt
else
  export SDK_ID="$sdk" SDK_TARGET="$target"
  root=$(dependency_package "sdk-$sdk-$target" "sdk-$sdk-$target")
  nix hash path "$root" > evidence/sdk.nar
fi
stage=compiler
driver=()
case "$(jq -er .kind evidence/compiler-definition.json)" in
  xcrun) cc=$(xcrun --sdk "$sdkname" --find clang); extra_compile=();;
  nix)
    export COMPILER_ID="$compiler"
    cc="$(dependency_package "compiler-$compiler" "$compiler")/bin/$(jq -r '.executable // "clang"' evidence/compiler-definition.json)"
    mapfile -t driver < <(jq -r '.arguments // [] | .[]' evidence/compiler-definition.json)
    if [ "$(basename "$cc")" = zig ]; then
      zig_cache=$(mktemp -d "$RUNNER_TEMP/zig-compile.XXXXXX")
      export ZIG_GLOBAL_CACHE_DIR="$zig_cache/global" ZIG_LOCAL_CACHE_DIR="$zig_cache/local"
    fi
    mapfile -t extra_compile < <(jq -r '.metadataFlags[]' evidence/profile.json);;
  *) echo "Unsupported compiler adapter" >&2; exit 2;;
esac
"$cc" "${driver[@]}" --version > evidence/compiler.txt
if [ "$(basename "$cc")" = zig ]; then "$cc" version >> evidence/compiler.txt; fi
sha256sum "$cc" | awk '{print $1}' > evidence/compiler.sha256
stage=source
if [ "$appkind" = asm ]; then
  src="tests/minimal-$arch.s"; flags=(); extra_compile=()
else
  srcroot=$(dependency_source "$(jq -er .sourceKey evidence/app.json)" "$(jq -er .source evidence/app.json)" evidence/source.json)
  src="$srcroot/$(jq -er .file evidence/app.json)"
  flags=(); while IFS= read -r flag; do flags+=("$flag"); done < <(jq -r '.flags[]' evidence/app.json)
fi
sha256sum "$src" | awk '{print $1}' > evidence/source.sha256
stage=compile
compile=("$cc" "${driver[@]}" -target "$triple" -isysroot "$root" ${flags[@]+"${flags[@]}"} ${extra_compile[@]+"${extra_compile[@]}"} -c "$src" -o evidence/main.o)
printf '%q ' "${compile[@]}" > evidence/compile-command.txt
"${compile[@]}"
stage=linker
if [ "$kind" = native ]; then ld=$(xcrun --find ld)
else
  export LINKER_ID="$linker"
  package=$(dependency_package "linker-$linker" "$linker")
  case "$kind" in mold) ld="$package/bin/ld64.mold";; lld) ld="$package/bin/ld64.lld";; cctools) ld=$(find -L "$package/bin" -type f -name '*-ld' -print -quit);; esac
  printf '%s\n' "$package" > evidence/linker-package.txt
fi
{ "$ld" --version || "$ld" -v || true; } > evidence/linker-version.txt 2>&1
sha256sum "$ld" | awk '{print $1}' > evidence/linker.sha256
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
frameworks=()
framework=$(jq -r '.framework // ""' evidence/app.json)
if [ -n "$framework" ]; then frameworks=(-framework "$framework"); fi
if [ "$appkind" = objc ]; then frameworks+=(-lobjc); fi
if [ "$kind" = native ]; then
  nativeflag=-ld_new; if [ "$linker" = apple-classic ]; then nativeflag=-ld_classic; fi
  cmd=("$cc" -target "$triple" -isysroot "$root" -Wl,"$nativeflag" -Wl,-no_adhoc_codesign evidence/main.o "${frameworks[@]}" -o "$exe")
else
  fixups=()
  if [ "$kind" != cctools ]; then fixups=(-fixup_chains); fi
  cmd=("$ld" -arch "$arch" -platform_version "$platform" "$min" "$ver" -no_adhoc_codesign "${fixups[@]}" -syslibroot "$root" evidence/main.o -lSystem "${frameworks[@]}" -o "$exe")
fi
printf '%q ' "${cmd[@]}" > evidence/link-command.txt
"${cmd[@]}"
cp "$exe" evidence/executable
stage=package
chmod 755 "$exe"
if [ "$bundle" = true ]; then chmod 644 "payload/$entry/Info.plist"; fi
# Independently verified later using the original retained executable.
bash scripts/package-canonical-app.sh "payload/$entry" evidence/payload.tar
echo complete > evidence/status.txt
