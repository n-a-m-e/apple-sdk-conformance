#!/usr/bin/env bash
# Invoke upstream build systems without changing application source.
set -e
case "${1:?adapter step required}" in
padmint)
xcodegen=$(nix build --no-link --print-out-paths "$NIXPKGS#xcodegen")
export PATH="$xcodegen/bin:$PATH"
xcodegen --version >> "$EVIDENCE/environment.txt"
echo "xcodegen=$xcodegen" >> "$EVIDENCE/declared-inputs.txt"
cd "$SOURCE_DIR"
# The upstream script checks git status of two generated files.
# Nix fetches a source snapshot without .git; record the unchanged
# snapshot locally solely for this upstream consistency check.
git init -q
git add ios/library.json ios/Sources/Info.plist
git -c user.name=Conformance -c user.email=conformance@example.invalid commit -qm 'Pinned source snapshot'
bash ios/scripts/package-release.sh "$EVIDENCE"
test -f "$EVIDENCE/PadMint-ios-unsigned.ipa"
  xcodebuild -project ios/PadMintLibrary.xcodeproj -target PadMintLibrary -configuration Release -sdk iphoneos -arch arm64 -showBuildSettings > "$BUILD_ROOT/effective-settings.txt"
  grep -E '^[[:space:]]+(MAC_OS_X_PRODUCT_BUILD_VERSION|MAC_OS_X_VERSION_ACTUAL|MAC_OS_X_VERSION_MAJOR|MAC_OS_X_VERSION_MINOR|ARCHS|CODE_SIGNING_ALLOWED|CODE_SIGNING_REQUIRED|COMPILER_INDEX_STORE_ENABLE|ONLY_ACTIVE_ARCH|LD_DETERMINISTIC_MODE|LD_GENERATE_MAP_FILE) = ' "$BUILD_ROOT/effective-settings.txt" | LC_ALL=C sort -u > "$EVIDENCE/effective-settings.txt"
  cat "$EVIDENCE/effective-settings.txt"
  for key in MAC_OS_X_PRODUCT_BUILD_VERSION MAC_OS_X_VERSION_ACTUAL MAC_OS_X_VERSION_MAJOR MAC_OS_X_VERSION_MINOR LD_DETERMINISTIC_MODE LD_GENERATE_MAP_FILE; do
    expected=$(nix eval --raw --file "$GITHUB_WORKSPACE/ci/official-policy.nix" "settings.$key")
    grep -Eq "^[[:space:]]+$key = $expected$" "$EVIDENCE/effective-settings.txt"
  done
  cat "$EVIDENCE/effective-settings.txt" >> "$EVIDENCE/declared-inputs.txt"
echo "APP_PATH=$SOURCE_DIR/ios/build/release/Payload/PadMint.app" >> "$GITHUB_ENV"
;;
compose)
java -version >> "$EVIDENCE/environment.txt" 2>&1
java -version >> "$EVIDENCE/declared-inputs.txt" 2>&1
cd "$SOURCE_DIR"
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" project iosApp/iosApp.xcodeproj iosApp
;;
people)
set -euo pipefail
java -version >> "$EVIDENCE/environment.txt" 2>&1
java -version >> "$EVIDENCE/declared-inputs.txt" 2>&1
cd "$SOURCE_DIR"
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" workspace PeopleInSpaceSwiftUI/PeopleInSpaceSwiftUI.xcodeproj/project.xcworkspace PeopleInSpaceSwiftUI 2>&1 | tee "$BUILD_ROOT/people-xcodebuild.log"
;;
day)
cd "$SOURCE_DIR"
git init -q
pin=$(jq -ce --arg ref "$REFERENCE" '.[$ref]' "$GITHUB_WORKSPACE/ci/official-sources.json")
git remote add origin "$(jq -r '"https://github.com/" + .owner + "/" + .repo + ".git"' <<< "$pin")"
git fetch --depth=1 origin "$(jq -er .rev <<< "$pin")"
git reset --mixed FETCH_HEAD
test -z "$(git status --porcelain)"
cp Cargo.lock "$BUILD_ROOT/day-Cargo.lock"
rustup target add aarch64-apple-ios
rustc -Vv >> "$EVIDENCE/environment.txt"
cargo -V >> "$EVIDENCE/environment.txt"
cargo metadata --locked --format-version 1 > /dev/null
day_version=$(jq -r .dayCli "$BUILD_ROOT/toolchain.json")
cargo install day-cli --version "=$day_version" --locked --root "$BUILD_ROOT/day-cli"
day="$BUILD_ROOT/day-cli/bin/day"
"$day" version >> "$EVIDENCE/environment.txt"
{ rustc -Vv; cargo -V; "$day" version; } >> "$EVIDENCE/declared-inputs.txt"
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
echo "APP_PATH=${apps[0]}" >> "$GITHUB_ENV"
;;
native)
xcodegen=$(nix build --no-link --print-out-paths "$NIXPKGS#xcodegen")
"$xcodegen/bin/xcodegen" --version >> "$EVIDENCE/environment.txt"
echo "xcodegen=$xcodegen" >> "$EVIDENCE/declared-inputs.txt"
cd "$SOURCE_DIR"
cp "$GITHUB_WORKSPACE/references/$REFERENCE.yml" conformance-project.yml
"$xcodegen/bin/xcodegen" generate --spec conformance-project.yml
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" project Reference.xcodeproj Reference
;;
dependencies)
set -euo pipefail
mkdir -p "$EVIDENCE/dependencies"
nix eval --json --file dependency-policy.nix "$REFERENCE" > "$EVIDENCE/dependencies/policy.json"
cd "$SOURCE_DIR"
# Original source locks are already covered by the immutable Nix source hash.
# Record the actual downloaded artifacts as candidate locks, not as a trusted lock.
find . -type f \( -name Cargo.lock -o -name go.sum -o -name go.mod -o -name Package.resolved -o -name gradle-wrapper.properties -o -name libs.versions.toml -o -name verification-metadata.xml -o -name gradle.lockfile \) -not -path '*/build/*' -print0 | sort -z | xargs -0 shasum -a 256 > "$EVIDENCE/dependencies/source-locks.sha256"
if [ -d "$GRADLE_USER_HOME/caches/modules-2/files-2.1" ]; then
  (cd "$GRADLE_USER_HOME/caches/modules-2/files-2.1" && find . -type f -print0 | sort -z | xargs -0 shasum -a 256) > "$EVIDENCE/dependencies/gradle-artifacts.sha256"
fi
if [ -d "$KONAN_DATA_DIR/dependencies" ]; then
  nix hash path "$KONAN_DATA_DIR/dependencies" > "$EVIDENCE/dependencies/konan-dependencies.narHash"
fi
;;
intermediates)
mkdir -p "$EVIDENCE/intermediates"
cd "$BUILD_ROOT"
find reference derived -type f \( -name '*.a' -o -name '*.klib' -o -name '*.swiftinterface' -o -name '*.o' -o -name '*.dylib' -o -name '*.LinkFileList' \) -print0 | sort -z | xargs -0 shasum -a 256 > "$EVIDENCE/intermediates/sha256.txt"
# Symbol tables for Kotlin static archives can identify changed function order.
find reference -type f -name '*.a' -path '*/build/*' -print0 | while IFS= read -r -d '' archive; do
  printf '\n### %s\n' "$archive"
  xcrun nm -n "$archive" || true
done > "$EVIDENCE/intermediates/kotlin-symbols.txt"
;;
link-diagnostics)
mkdir -p "$EVIDENCE/link-diagnostics"
# Maps are diagnostics only. They are never inserted into the app.
find "$BUILD_ROOT" -type f -name '*LinkMap*.txt' -not -path "$EVIDENCE/*" -print0 | tar --null -T - -cf "$EVIDENCE/link-diagnostics/maps.tar"
;;
*) echo "Unknown adapter step: $1" >&2; exit 2;;
esac
