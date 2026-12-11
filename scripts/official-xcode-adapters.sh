#!/usr/bin/env bash
# Original workflow commands; preserve independent step environment and exit status.
set -e
case "${1:?adapter step required}" in
expanded)
set -euo pipefail
java -version >> "$EVIDENCE/environment.txt" 2>&1
if [ "$PROFILE" != baseline ]; then java -version >> "$EVIDENCE/declared-inputs.txt" 2>&1; fi
kind=$(jq -er .xcode.kind "$EVIDENCE/reference.json")
path=$(jq -er .xcode.path "$EVIDENCE/reference.json")
scheme=$(jq -er .xcode.scheme "$EVIDENCE/reference.json")
cd "$SOURCE_DIR"
test -d "$path"
# Retain the original Gradle wrapper and project integration.
# Xcode may generate its normal build products and SwiftPM linkage.
xcodebuild "-$kind" "$path" -list -json > "$EVIDENCE/xcode-project.json"
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" "$kind" "$path" "$scheme"
;;
padmint)
xcodegen=$(nix build --no-link --print-out-paths "$NIXPKGS#xcodegen")
export PATH="$xcodegen/bin:$PATH"
xcodegen --version >> "$EVIDENCE/environment.txt"
if [ "$PROFILE" != baseline ]; then echo "xcodegen=$xcodegen" >> "$EVIDENCE/declared-inputs.txt"; fi
cd "$SOURCE_DIR"
# The upstream script checks git status of two generated files.
# Nix fetches a source snapshot without .git; record the unchanged
# snapshot locally solely for this upstream consistency check.
git init -q
git add ios/library.json ios/Sources/Info.plist
git -c user.name=Conformance -c user.email=conformance@example.invalid commit -qm 'Pinned source snapshot'
bash ios/scripts/package-release.sh "$EVIDENCE"
test -f "$EVIDENCE/PadMint-ios-unsigned.ipa"
if [ "$PROFILE" != baseline ]; then
  xcodebuild -project ios/PadMintLibrary.xcodeproj -target PadMintLibrary -configuration Release -sdk iphoneos -arch arm64 -showBuildSettings > "$BUILD_ROOT/effective-settings.txt"
  grep -E '^[[:space:]]+(MAC_OS_X_PRODUCT_BUILD_VERSION|MAC_OS_X_VERSION_ACTUAL|MAC_OS_X_VERSION_MAJOR|MAC_OS_X_VERSION_MINOR|ARCHS|CODE_SIGNING_ALLOWED|CODE_SIGNING_REQUIRED|COMPILER_INDEX_STORE_ENABLE|ONLY_ACTIVE_ARCH|LD_DETERMINISTIC_MODE|LD_GENERATE_MAP_FILE) = ' "$BUILD_ROOT/effective-settings.txt" | LC_ALL=C sort -u > "$EVIDENCE/effective-settings.txt"
  cat "$EVIDENCE/effective-settings.txt"
  for key in MAC_OS_X_PRODUCT_BUILD_VERSION MAC_OS_X_VERSION_ACTUAL MAC_OS_X_VERSION_MAJOR MAC_OS_X_VERSION_MINOR LD_DETERMINISTIC_MODE LD_GENERATE_MAP_FILE; do
    expected=$(nix eval --raw --file "$GITHUB_WORKSPACE/xcode-policy.nix" "settings.$key")
    grep -Eq "^[[:space:]]+$key = $expected$" "$EVIDENCE/effective-settings.txt"
  done
  cat "$EVIDENCE/effective-settings.txt" >> "$EVIDENCE/declared-inputs.txt"
fi
echo "APP_PATH=$SOURCE_DIR/ios/build/release/Payload/PadMint.app" >> "$GITHUB_ENV"
;;
compose)
java -version >> "$EVIDENCE/environment.txt" 2>&1
if [ "$PROFILE" != baseline ]; then java -version >> "$EVIDENCE/declared-inputs.txt" 2>&1; fi
cd "$SOURCE_DIR"
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" project iosApp/iosApp.xcodeproj iosApp
;;
people)
set -euo pipefail
java -version >> "$EVIDENCE/environment.txt" 2>&1
if [ "$PROFILE" != baseline ]; then java -version >> "$EVIDENCE/declared-inputs.txt" 2>&1; fi
cd "$SOURCE_DIR"
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" workspace PeopleInSpaceSwiftUI/PeopleInSpaceSwiftUI.xcodeproj/project.xcworkspace PeopleInSpaceSwiftUI 2>&1 | tee "$BUILD_ROOT/people-xcodebuild.log"
if [ "$PROFILE" = people-objc-small ]; then
  # Verify the flag reaches the actual linker driver, not just the build setting.
  grep -E "(clang|swiftc).*objc_stubs_small" "$BUILD_ROOT/people-xcodebuild.log" > "$EVIDENCE/objc-link-commands.txt"
  test -s "$EVIDENCE/objc-link-commands.txt"
fi
;;
day)
cd "$SOURCE_DIR"
git init -q
git remote add origin https://github.com/daybrite/Day-Showcase.git
git fetch --depth=1 origin a7c1d151061435bb2f0e359787dd9d67330c2705
git reset --mixed FETCH_HEAD
test -z "$(git status --porcelain)"
cp Cargo.lock "$BUILD_ROOT/day-Cargo.lock"
rustup target add aarch64-apple-ios
rustc -Vv >> "$EVIDENCE/environment.txt"
cargo -V >> "$EVIDENCE/environment.txt"
cargo metadata --locked --format-version 1 > /dev/null
day_version=0.7.20
if [ "$PROFILE" != baseline ]; then day_version=$(jq -r .dayCli "$BUILD_ROOT/toolchain.json"); fi
cargo install day-cli --version "=$day_version" --locked --root "$BUILD_ROOT/day-cli"
day="$BUILD_ROOT/day-cli/bin/day"
"$day" version >> "$EVIDENCE/environment.txt"
if [ "$PROFILE" != baseline ]; then { rustc -Vv; cargo -V; "$day" version; } >> "$EVIDENCE/declared-inputs.txt"; fi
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
if [ "$PROFILE" != baseline ]; then echo "xcodegen=$xcodegen" >> "$EVIDENCE/declared-inputs.txt"; fi
cd "$SOURCE_DIR"
cp "$GITHUB_WORKSPACE/references/$REFERENCE.yml" conformance-project.yml
"$xcodegen/bin/xcodegen" generate --spec conformance-project.yml
bash "$GITHUB_WORKSPACE/scripts/build-official-xcode-project.sh" project Reference.xcodeproj Reference
;;
graphics)
# gd's ordinary iOS route uses its own SDK and linker, even on Mac.
# This experimental route asks Xcode to build the generated Godot project.
# The Go archive is still upstream-generated: a match is NOT a full official SDK qualification.
echo "scope=experimental-mixed-toolchain" >> "$EVIDENCE/environment.txt"
sample=$(nix flake prefetch --json "$(nix eval --raw --file references.nix graphics-gd.fixture)")
echo "$sample" | jq -r '.hash' >> "$EVIDENCE/environment.txt"
mkdir "$BUILD_ROOT/samples"
cp -R "$(echo "$sample" | jq -er '.storePath')/." "$BUILD_ROOT/samples/"
chmod -R u+w "$BUILD_ROOT/samples"
cd "$BUILD_ROOT/samples"
# Use the sample's own committed module graph, not a floating gd installation.
cp go.mod "$BUILD_ROOT/sample-go.mod"
cp go.sum "$BUILD_ROOT/sample-go.sum"
go_root=$(nix build --no-link --print-out-paths "$NIXPKGS#go")
export PATH="$go_root/bin:$PATH"
export GOTOOLCHAIN=go1.27.0
if [ "$PROFILE" != baseline ]; then
  export GOTOOLCHAIN="go$(jq -r .go "$BUILD_ROOT/toolchain.json")"
  echo "go-launcher=$go_root" >> "$EVIDENCE/declared-inputs.txt"
fi
go version >> "$EVIDENCE/environment.txt"
if [ "$PROFILE" != baseline ]; then go version >> "$EVIDENCE/declared-inputs.txt"; fi
go tool gd version || true
cd 1d/helloworld
# Build the build tool for the host before setting target GOOS.
GOOS=darwin GOARCH=arm64 CGO_ENABLED=1 go build -o "$BUILD_ROOT/gd" graphics.gd/cmd/gd
# The upstream macOS run path builds darwin_universal.dylib before
# starting Godot. Import in headless editor mode before device export.
GOOS=darwin GOARCH=arm64 CGO_ENABLED=1 "$BUILD_ROOT/gd" run -- --headless --import
test -s graphics/darwin_universal.dylib
test -s graphics/icon.svg.import
GOOS=ios GOARCH=arm64 CGO_ENABLED=1 "$BUILD_ROOT/gd" build
cmp ../../go.mod "$BUILD_ROOT/sample-go.mod"
cmp ../../go.sum "$BUILD_ROOT/sample-go.sum"
project=$(find "$BUILD_ROOT/samples" -name '*.xcodeproj' -type d -print | head -n1)
test -n "$project"
xcodebuild -project "$project" -list
xcodebuild -project "$project" -target "$(basename "$project" .xcodeproj)" \
  -configuration Release -sdk iphoneos -arch arm64 \
  SYMROOT="$BUILD_ROOT/derived/Build/Products" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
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
if [ -f "$BUILD_ROOT/samples/go.sum" ]; then
  (cd "$BUILD_ROOT/samples" && shasum -a 256 go.mod go.sum) > "$EVIDENCE/dependencies/go-sample.sha256"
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
if [ "$PROFILE" = link-diagnostics ]; then
  find "$BUILD_ROOT" -type d \( -name '*.ld-snapshot' -o -name '*.ld_snapshot' \) -prune -print > "$EVIDENCE/link-diagnostics/snapshot-paths.txt"
  # Preserve snapshots only on manual diagnostic runs. They may contain SDK inputs;
  # do not upload them, just record paths and the linker output in CI.
fi
;;
*) echo "Unknown adapter step: $1" >&2; exit 2;;
esac
