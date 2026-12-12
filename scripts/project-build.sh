#!/usr/bin/env bash
# Both builders consume the same committed Xcode workspace and local dependencies.
set -euo pipefail
umask 022
source scripts/dependencies.sh
evidence="$PWD/evidence"
workspace="$PWD"
cfg="$evidence/case.json"
jq -e .appDefinition "$cfg" > "$evidence/app.json"
app="$evidence/app.json"
src=$(dependency_source "$(jq -er .sourceKey "$app")" "$(jq -er .source "$app")" "$evidence/source.json")
test "$(jq -er .hash "$evidence/source.json")" = "$(jq -er .sourceNarHash "$app")"
work=$(mktemp -d "$RUNNER_TEMP/project.XXXXXX")
trap 'rm -rf "$work"' EXIT
cp -a "$src/$(jq -er .directory "$app")/." "$work/"
chmod -R u+w "$work"
cd "$work"
{ uname -srm; printf 'image=%s/%s\n' "${ImageOS:-unknown}" "${ImageVersion:-unknown}"; } > "$evidence/host.txt"
sha256sum Podfile.lock Pods/Manifest.lock > "$evidence/dependencies.sha256"
cmp Podfile.lock Pods/Manifest.lock
project=$(jq -er .workspace "$app")
scheme=$(jq -er .scheme "$app")
configuration=$(jq -er .configuration "$app")
# Nix resolves dependency packages from the repository, not the copied project.
cd "$workspace"
if [ "$(jq -er .sdk "$cfg")" = apple ]; then
  nix eval --json --file xcode-policy.nix > "$evidence/xcode-policy.json"
  bash scripts/select-official-xcode.sh "$evidence/xcode-policy.json" iphonesimulator
  cc=$(xcrun --sdk iphonesimulator --find clang)
  ld=$(xcrun --sdk iphonesimulator --find ld)
  { xcodebuild -version; xcrun --sdk iphonesimulator --show-sdk-build-version; } > "$evidence/toolchain.txt"
  sha256sum "$cc" "$ld" | awk '{print $1}' >> "$evidence/toolchain.txt"
  cmd=(xcodebuild -workspace "$project" -scheme "$scheme" -configuration "$configuration"
    -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work/derived"
    ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
    'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign' -disableAutomaticPackageResolution build)
  product="$work/derived/Build/Products/$configuration-iphonesimulator/App.app"
else
  dist=$(dependency_package isim-distribution isim-distribution)
  cc=$(dependency_package project-clang "$(jq -er .compiler "$cfg")")/bin/clang
  ld=$(dependency_package project-linker "$(jq -er .linker "$cfg")")/bin/ld64.lld
  export PATH="$(dirname "$ld"):$(dirname "$cc"):$PATH"
  export CLANG="$cc" ISIM_SDK="$dist/sdk" ISIM_BUILD_VERBOSE=1
  # Upstream prefers a sibling linker to PATH. Refuse an unintended sibling.
  sibling="$(dirname "$(realpath "$cc")")/ld64.lld"
  if [ -x "$sibling" ]; then test "$(realpath "$sibling")" = "$(realpath "$ld")"; fi
  test "$(realpath "$(command -v ld64.lld)")" = "$(realpath "$ld")"
  { printf 'iSim release NAR: '; nix hash path "$dist"; printf 'SDK NAR: '; nix hash path "$ISIM_SDK";
    "$cc" --version; "$ld" --version; sha256sum "$cc" "$ld" | awk '{print $1}'; } > "$evidence/toolchain.txt"
  cmd=("$dist/bin/isim" build -workspace "$project" -scheme "$scheme" -configuration "$configuration"
    -o "$work/products" -disableAutomaticPackageResolution
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO 'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign')
  product="$work/products/App.app"
fi
printf '%q ' "${cmd[@]}" > "$evidence/build-command.txt"
cd "$work"
"${cmd[@]}"
test -f "$product/Info.plist"
leaf=$(python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["CFBundleExecutable"])' "$product/Info.plist")
test "$leaf" = "$(jq -er .leaf "$app")"
test -f "$product/$leaf"
test ! -e "$product/_CodeSignature" && test ! -e "$product/embedded.mobileprovision"
cp "$product/$leaf" "$evidence/executable"
bash "$workspace/scripts/package-canonical-app.sh" "$product" "$evidence/payload.tar"
