#!/usr/bin/env bash
# Native upstream projects use the same case, evidence and replica lifecycle.
set -euo pipefail
umask 022
source scripts/dependencies.sh
export EVIDENCE="$PWD/evidence"
export REFERENCE=$(jq -er .app <<< "$CASE_JSON")
adapter=$(jq -er .adapter <<< "$CASE_JSON")
export BUILD_ROOT=$(nix eval --raw --file ci/official-policy.nix buildRoot)
test ! -e "$BUILD_ROOT"
mkdir -p "$BUILD_ROOT/tmp"
stage=setup
trap 'rc=$?; if [ "$rc" != 0 ]; then printf "%s\n" "$stage" > "$EVIDENCE/failure-stage.txt"; fi; rm -rf "$BUILD_ROOT"' EXIT
export TMPDIR="$BUILD_ROOT/tmp" SOURCE_DIR="$BUILD_ROOT/reference"
export GRADLE_USER_HOME="$BUILD_ROOT/gradle" KONAN_DATA_DIR="$BUILD_ROOT/konan"
export SOURCE_DATE_EPOCH=$(jq -er .source.lastModified <<< "$CASE_JSON")
while IFS= read -r entry; do export "$entry"; done < <(nix eval --json --file ci/official-policy.nix environment | jq -r 'to_entries[] | "\(.key)=\(.value)"')
touch "$GIT_CONFIG_GLOBAL"
tools=$(dependency_package official-tools official-tools)
export PATH="$tools/bin:$PATH"
nix eval --raw --file ci/official-policy.nix xcconfig > "$BUILD_ROOT/reproducible.xcconfig"
export XCODE_XCCONFIG_FILE="$BUILD_ROOT/reproducible.xcconfig"
nix eval --json --file ci/official-policy.nix toolchain > "$BUILD_ROOT/toolchain.json"
if [ "$(jq -er .toolchain <<< "$CASE_JSON")" = day ]; then
  nix eval --json --file ci/official-policy.nix dayToolchain | jq -s '.[0] * .[1] | del(.iosSDKBuild)' "$BUILD_ROOT/toolchain.json" - > "$BUILD_ROOT/day-toolchain.json"
  mv "$BUILD_ROOT/day-toolchain.json" "$BUILD_ROOT/toolchain.json"
fi
stage=toolchain
bash scripts/select-official-xcode.sh "$BUILD_ROOT/toolchain.json" iphoneos
{ xcodebuild -version; xcrun --sdk iphoneos --show-sdk-build-version; uname -m; echo "$tools"; } > "$EVIDENCE/toolchain.txt"
{ sw_vers; printf 'image=%s/%s\n' "${ImageOS:-unknown}" "${ImageVersion:-unknown}"; } > "$EVIDENCE/host.txt"
stage=source
pin=$(jq -ce .source <<< "$CASE_JSON")
uri=$(jq -r '"github:" + .owner + "/" + .repo + "/" + .rev' <<< "$pin")
nix flake prefetch --json "$uri" > "$EVIDENCE/source.json"
test "$(jq -er .hash "$EVIDENCE/source.json")" = "$(jq -er .narHash <<< "$pin")"
mkdir -p "$SOURCE_DIR"
cp -R "$(jq -er .storePath "$EVIDENCE/source.json")/." "$SOURCE_DIR/"
chmod -R u+w "$SOURCE_DIR"
# Some upstream builds require actual Git metadata. Attach the real pinned
# commit to the already NAR-verified snapshot and require a clean checkout.
case "$adapter" in
padmint|day)
  git -C "$SOURCE_DIR" init -q
  git -C "$SOURCE_DIR" remote add origin "https://github.com/$(jq -er .owner <<< "$pin")/$(jq -er .repo <<< "$pin").git"
  git -C "$SOURCE_DIR" fetch --depth=1 origin "$(jq -er .rev <<< "$pin")"
  git -C "$SOURCE_DIR" reset --mixed FETCH_HEAD
  test "$(git -C "$SOURCE_DIR" rev-parse HEAD)" = "$(jq -er .rev <<< "$pin")"
  test -z "$(git -C "$SOURCE_DIR" status --porcelain)"
  git -C "$SOURCE_DIR" rev-parse HEAD > "$EVIDENCE/source-commit.txt"
  ;;
esac
stage=build
case "$adapter" in
padmint)
xcodegen=$(command -v xcodegen)
xcodegen --version >> "$EVIDENCE/host.txt"
echo "xcodegen=$xcodegen" >> "$EVIDENCE/toolchain.txt"
cd "$SOURCE_DIR"
bash ios/scripts/package-release.sh "$EVIDENCE"
test -f "$EVIDENCE/PadMint-ios-unsigned.ipa"
APP_PATH="$SOURCE_DIR/ios/build/release/Payload/PadMint.app"
;;
compose)
java -version >> "$EVIDENCE/host.txt" 2>&1
java -version >> "$EVIDENCE/toolchain.txt" 2>&1
cd "$SOURCE_DIR"
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" project iosApp/iosApp.xcodeproj iosApp
;;
people)
set -euo pipefail
java -version >> "$EVIDENCE/host.txt" 2>&1
java -version >> "$EVIDENCE/toolchain.txt" 2>&1
cd "$SOURCE_DIR"
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" workspace PeopleInSpaceSwiftUI/PeopleInSpaceSwiftUI.xcodeproj/project.xcworkspace PeopleInSpaceSwiftUI 2>&1 | tee "$BUILD_ROOT/people-xcodebuild.log"
;;
day)
cd "$SOURCE_DIR"
cp Cargo.lock "$BUILD_ROOT/day-Cargo.lock"
rustup target add aarch64-apple-ios
rustc -Vv >> "$EVIDENCE/host.txt"
cargo -V >> "$EVIDENCE/host.txt"
cargo metadata --locked --format-version 1 > /dev/null
day_version=$(jq -r .dayCli "$BUILD_ROOT/toolchain.json")
cargo install day-cli --version "=$day_version" --locked --root "$BUILD_ROOT/day-cli"
day="$BUILD_ROOT/day-cli/bin/day"
"$day" version >> "$EVIDENCE/host.txt"
{ rustc -Vv; cargo -V; "$day" version; } >> "$EVIDENCE/toolchain.txt"
"$day" pack --target ios-uikit --no-version-in-name --format json --no-sign
cmp Cargo.lock "$BUILD_ROOT/day-Cargo.lock"
shopt -s nullglob
ipas=(build/day/dist/*-unsigned.ipa)
test "${#ipas[@]}" -eq 1
cp "${ipas[0]}" "$EVIDENCE/Day-Showcase-ios-unsigned.ipa"
mkdir -p "$BUILD_ROOT/day-payload"
unzip -q "$EVIDENCE/Day-Showcase-ios-unsigned.ipa" -d "$BUILD_ROOT/day-payload"
apps=("$BUILD_ROOT/day-payload/Payload/"*.app)
test "${#apps[@]}" -eq 1
APP_PATH="${apps[0]}"
;;
native)
xcodegen=$(command -v xcodegen)
"$xcodegen" --version >> "$EVIDENCE/host.txt"
echo "xcodegen=$xcodegen" >> "$EVIDENCE/toolchain.txt"
cd "$SOURCE_DIR"
cp "$GITHUB_WORKSPACE/references/$REFERENCE.yml" conformance-project.yml
"$xcodegen" generate --spec conformance-project.yml
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" project Reference.xcodeproj Reference
;;
*) exit 2;;
esac
stage=package
# Retain resolved dependency identities, not copies of dependency caches.
cd "$SOURCE_DIR"
find . -type f \( -name Cargo.lock -o -name Package.resolved -o -name gradle-wrapper.properties -o -name libs.versions.toml -o -name gradle.lockfile \) -not -path '*/build/*' -print0 | sort -z | xargs -0 sha256sum > "$EVIDENCE/dependencies.sha256"
if [ -d "$GRADLE_USER_HOME/caches/modules-2/files-2.1" ]; then
  (cd "$GRADLE_USER_HOME/caches/modules-2/files-2.1" && find . -type f -print0 | sort -z | xargs -0 sha256sum) >> "$EVIDENCE/dependencies.sha256"
fi
if [ -d "$KONAN_DATA_DIR/dependencies" ]; then nix hash path "$KONAN_DATA_DIR/dependencies" >> "$EVIDENCE/dependencies.sha256"; fi
if [ -z "${APP_PATH:-}" ]; then
  shopt -s nullglob
  apps=("$BUILD_ROOT/derived/Build/Products/Release-iphoneos/"*.app)
  test "${#apps[@]}" = 1
  APP_PATH="${apps[0]}"
fi
test -f "$APP_PATH/Info.plist"
executable=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$APP_PATH/Info.plist")
test -f "$APP_PATH/$executable"
cp "$APP_PATH/$executable" "$EVIDENCE/executable"
test ! -e "$APP_PATH/embedded.mobileprovision"
test ! -d "$APP_PATH/_CodeSignature"
bash "$GITHUB_WORKSPACE/scripts/package-canonical-app.sh" "$APP_PATH" "$EVIDENCE/payload.tar"
