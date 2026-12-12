#!/usr/bin/env bash
# Both builders consume the same committed Xcode workspace and local dependencies.
set -euo pipefail
umask 022
source scripts/dependencies.sh
evidence="$PWD/evidence"
workspace="$PWD"
cfg="$evidence/case.json"
jq -e .appDefinition "$cfg" > "$evidence/app.json"
jq -e .sdkDefinition "$cfg" > "$evidence/sdk.json"
jq -e .compilerDefinition "$cfg" > "$evidence/compiler-definition.json"
jq -e .linkerDefinition "$cfg" > "$evidence/linker.json"
jq -e .profile "$cfg" > "$evidence/profile.json"
app="$evidence/app.json"
src=$(dependency_source "$(jq -er .sourceKey "$app")" "$(jq -er .source "$app")" "$evidence/source.json")
test "$(jq -er .hash "$evidence/source.json")" = "$(jq -er .sourceNarHash "$app")"
work=$(mktemp -d "$RUNNER_TEMP/project.XXXXXX")
stage=source
trap 'rc=$?; if [ "$rc" != 0 ]; then printf "%s\n" "$stage" > "$evidence/failure-stage.txt"; fi; rm -rf "$work"' EXIT
cp -a "$src/$(jq -er .directory "$app")/." "$work/"
chmod -R u+w "$work"
cd "$work"
{ uname -srm; printf 'image=%s/%s\n' "${ImageOS:-unknown}" "${ImageVersion:-unknown}"; } > "$evidence/host.txt"
mapfile -t locks < <(jq -r '.lockfiles // [] | .[]' "$app")
: > "$evidence/dependencies.sha256"
if [ "${#locks[@]}" -gt 0 ]; then
  sha256sum "${locks[@]}" > "$evidence/dependencies.sha256"
fi
if [ -f Podfile.lock ]; then cmp Podfile.lock Pods/Manifest.lock; fi
project=$(jq -er .container "$app")
case "$project" in
  *.xcworkspace) container=(-workspace "$project");;
  *.xcodeproj) container=(-project "$project");;
  *) exit 2;;
esac
leaf=$(jq -er .leaf "$app")
swift=$(jq -r '.swift // false' "$app")
scheme=$(jq -er .scheme "$app")
configuration=$(jq -er .configuration "$app")
# Nix resolves dependency packages from the repository, not the copied project.
cd "$workspace"
stage=toolchain
if [ "$(jq -er .sdk "$cfg")" = apple ]; then
  nix eval --json --file xcode-policy.nix > "$evidence/xcode-policy.json"
  bash scripts/select-official-xcode.sh "$evidence/xcode-policy.json" iphonesimulator
  cc=$(xcrun --sdk iphonesimulator --find clang)
  ld=$(xcrun --sdk iphonesimulator --find ld)
  { xcodebuild -version; xcrun --sdk iphonesimulator --show-sdk-build-version; } > "$evidence/toolchain.txt"
  sha256sum "$cc" "$ld" | awk '{print $1}' >> "$evidence/toolchain.txt"
  if [ "$swift" = true ]; then
    swiftc=$(xcrun --sdk iphonesimulator --find swiftc)
    "$swiftc" --version >> "$evidence/toolchain.txt"
    sha256sum "$swiftc" | awk '{print $1}' >> "$evidence/toolchain.txt"
  fi
  cmd=(xcodebuild "${container[@]}" -scheme "$scheme" -configuration "$configuration"
    -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work/derived"
    ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
    'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign' -disableAutomaticPackageResolution build)
  product="$work/derived/Build/Products/$configuration-iphonesimulator/$leaf.app"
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
  if [ "$swift" = true ]; then
    export ISIM_SWIFT_TOOLCHAIN
    ISIM_SWIFT_TOOLCHAIN=$(dependency_package project-swift isim-swift)
    { printf 'Swift compiler NAR: '; nix hash path "$ISIM_SWIFT_TOOLCHAIN";
      "$ISIM_SWIFT_TOOLCHAIN/bin/swift-frontend" --version; } >> "$evidence/toolchain.txt"
    # Keep upstream's exact version/ABI check; never modify the reported version.
    "$dist/bin/isim" toolchain status | tee -a "$evidence/toolchain.txt"
  fi
  cmd=("$dist/bin/isim" build "${container[@]}" -scheme "$scheme" -configuration "$configuration"
    -o "$work/products" -disableAutomaticPackageResolution
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO 'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign')
  product="$work/products/$leaf.app"
fi
printf '%q ' "${cmd[@]}" > "$evidence/build-command.txt"
cd "$work"
stage=build
"${cmd[@]}"
stage=package
test -f "$product/Info.plist"
leaf=$(python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["CFBundleExecutable"])' "$product/Info.plist")
test "$leaf" = "$(jq -er .leaf "$app")"
test -f "$product/$leaf"
test ! -e "$product/_CodeSignature" && test ! -e "$product/embedded.mobileprovision"
cp "$product/$leaf" "$evidence/executable"
bash "$workspace/scripts/package-canonical-app.sh" "$product" "$evidence/payload.tar"
