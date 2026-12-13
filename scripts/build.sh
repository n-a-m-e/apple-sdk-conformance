#!/usr/bin/env bash
set -euo pipefail
source scripts/dependencies.sh
mkdir -p evidence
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
min=$(jq -er .profile.deploymentVersion evidence/case.json); ver=$(jq -er .profile.sdkVersion evidence/case.json)
leaf=$(jq -er .appDefinition.leaf evidence/case.json)
appkind=$(jq -er .appDefinition.kind evidence/case.json)
bundle=$(jq -r .appDefinition.bundle evidence/case.json)
platform=ios; sdkname=iphoneos
if [[ "$target" == simulator* ]]; then platform=ios-simulator; sdkname=iphonesimulator; fi
kind=$(jq -er .linkerDefinition.kind evidence/case.json)
stage=sdk
if [ "$sdk" = apple ]; then
  nix eval --json --file xcode-policy.nix > evidence/xcode-policy.json
  source scripts/select-official-xcode.sh evidence/xcode-policy.json "$sdkname"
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
case "$(jq -er .compilerDefinition.kind evidence/case.json)" in
  xcrun) cc=$(xcrun --sdk "$sdkname" --find clang); extra_compile=();;
  nix)
    export COMPILER_ID="$compiler"
    cc="$(dependency_package "compiler-$compiler" "$compiler")/bin/$(jq -r '.compilerDefinition.executable // "clang"' evidence/case.json)"
    mapfile -t driver < <(jq -r '.compilerDefinition.arguments // [] | .[]' evidence/case.json)
    if [ "$(basename "$cc")" = zig ]; then
      zig_cache=$(mktemp -d "$RUNNER_TEMP/zig-compile.XXXXXX")
      export ZIG_GLOBAL_CACHE_DIR="$zig_cache/global" ZIG_LOCAL_CACHE_DIR="$zig_cache/local"
    fi
    mapfile -t extra_compile < <(jq -r '.profile.metadataFlags[]' evidence/case.json);;
  *) echo "Unsupported compiler adapter" >&2; exit 2;;
esac
"$cc" "${driver[@]}" --version > evidence/compiler.txt
if [ "$(basename "$cc")" = zig ]; then "$cc" version >> evidence/compiler.txt; fi
sha256sum "$cc" | awk '{print $1}' > evidence/compiler.sha256
stage=source
if [ "$appkind" = asm ]; then
  src="tests/minimal-$arch.s"; flags=(); extra_compile=()
else
  srcroot=$(dependency_source "$(jq -er .appDefinition.sourceKey evidence/case.json)" "$(jq -er .appDefinition.source evidence/case.json)" evidence/source.json)
  src="$srcroot/$(jq -er .appDefinition.file evidence/case.json)"
  flags=(); while IFS= read -r flag; do flags+=("$flag"); done < <(jq -r '.appDefinition.flags[]' evidence/case.json)
  embed_dir=$(jq -r '.appDefinition.embedDir // empty' evidence/case.json)
  if [ -n "$embed_dir" ]; then
    test -d "$srcroot/$embed_dir"
    flags+=("--embed-dir=$srcroot/$embed_dir")
  fi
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
stage=prepare-bundle
unset RC_UUID_SALT LD_FORCE_LEGACY_VERSION_LOAD_CMDS
mkdir -p payload
if [ "$bundle" = true ]; then
  entry=$(jq -er .appDefinition.bundleName evidence/case.json)
  dest="payload/$entry"
  mkdir -p "$dest"
  plist=$(realpath "$srcroot/$(jq -er .appDefinition.plist evidence/case.json)")
  [[ "$plist" == "$srcroot/"* ]]
  if jq -e '.appDefinition.template == true' evidence/case.json >/dev/null; then
    # Use the pinned fixture repository's original Apple plist merger.
    jq -n --arg plist "$plist" --arg out "$dest/Info.plist" --arg leaf "$leaf" \
      '{plists:[$plist],forced_plists:[{CFBundleExecutable:$leaf}],output:$out,binary:false,target:$leaf,
        variable_substitutions:{PRODUCT_NAME:$leaf,PRODUCT_BUNDLE_IDENTIFIER:("org.example."+$leaf),PRODUCT_BUNDLE_PACKAGE_TYPE:"AAPL"}}' > evidence/plist-control.json
    python3 "$srcroot/tools/plisttool/plisttool.py" evidence/plist-control.json
  else
    install -m 644 "$plist" "$dest/Info.plist"
  fi
  while IFS=
else entry="$leaf"; exe="payload/$leaf"; fi
frameworks=()
framework=$(jq -r '.appDefinition.framework // ""' evidence/case.json)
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
stage=link
"${cmd[@]}"
cp "$exe" evidence/executable
stage=package
chmod 755 "$exe"
if [ "$bundle" = true ]; then chmod 644 "payload/$entry/Info.plist"; fi
# Independently verified later using the original retained executable.
tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
  -cf evidence/payload.tar -C payload "$entry"
\t' read -r from to; do
    resource=$(realpath "$srcroot/$from")
    [[ "$resource" == "$srcroot/"* ]]
    test "$to" != "$leaf" && test ! -e "$dest/$to"
    install -D -m 644 "$resource" "$dest/$to"
  done < <(jq -r '.appDefinition.resources // [] | .[] | [.source,.destination] | @tsv' evidence/case.json)
  (cd "$dest" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum) > evidence/bundle-inputs.sha256
  exe="$dest/$leaf"
else entry="$leaf"; exe="payload/$leaf"; fi
frameworks=()
framework=$(jq -r '.appDefinition.framework // ""' evidence/case.json)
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
stage=link
"${cmd[@]}"
cp "$exe" evidence/executable
stage=package
chmod 755 "$exe"
if [ "$bundle" = true ]; then chmod 644 "payload/$entry/Info.plist"; fi
# Independently verified later using the original retained executable.
tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
  -cf evidence/payload.tar -C payload "$entry"
