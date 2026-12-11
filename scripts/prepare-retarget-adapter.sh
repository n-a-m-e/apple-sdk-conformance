#!/usr/bin/env bash
# Original workflow commands; preserve independent step environment and exit status.
set -e
case "${1:?adapter step required}" in
release)
set -euo pipefail
tag=$(nix eval --raw --file sdks.nix "candidates.$SDK.release")
arch=${TARGET%%-*}
if [ "$SDK" = minidarwin ]; then
  bash scripts/resolve-minidarwin-sdk.sh "$arch" "$EVIDENCE/release-asset.json"
else
  bash scripts/resolve-release-sdk.sh ravynos "$EVIDENCE/release-asset.json"
fi
jq -r '.assets[] | [.name,.digest,.size] | @tsv' "$EVIDENCE/release-asset.json.release.json" | tee "$EVIDENCE/release-assets.tsv"
jq -n --arg source "$SDK_SOURCE" --arg tag "$tag" --slurpfile asset "$EVIDENCE/release-asset.json" '{source:$source,release:$tag,asset:$asset[0],qualification:"pinned release; component provenance audit separate"}' > "$EVIDENCE/source.json"
sysroot=$(jq -er .original "$EVIDENCE/release-asset.json.sdk.json")
find "$sysroot" -name 'unistd.h' -o -name 'libSystem*' > "$EVIDENCE/sdk-layout.txt"
echo "SYSROOT=$sysroot" >> "$GITHUB_ENV"
;;
darling)
set -euo pipefail
# Reuse the upstream pinned SDK output; no Apple SDK is fetched for this adapter.
# The upstream overlay overrides compilers even for Linux: the
# locked Nixpkgs rejects its unexpected clang override arguments.
# Import the upstream package directly against its own pinned
# Nixpkgs input, without activating its cross-toolchain overlay.
expr='let upstream = builtins.getFlake (builtins.getEnv "SDK_SOURCE"); pkgs = upstream.inputs.nixpkgs.legacyPackages.x86_64-linux; in (pkgs.callPackage (upstream.outPath + "/packages/darling") {}).sdk'
printf '%s\n' "$expr" > "$EVIDENCE/darling-package-expression.txt"
nix derivation show --recursive --impure --expr "$expr" > "$EVIDENCE/derivation.json"
# Reject explicitly named Apple SDK derivations (Darling's own SDK is separate).
if jq -r 'keys[]' "$EVIDENCE/derivation.json" | grep -Ei '/[^/]*-(apple-sdk|MacOSX[0-9]+[.][0-9]+[.]sdk)' > "$EVIDENCE/proprietary-sdk-block.txt"; then
  cat "$EVIDENCE/proprietary-sdk-block.txt"
  exit 1
fi
p=$(nix build --impure --no-link --print-out-paths --expr "$expr")
echo "$p" > "$EVIDENCE/package.txt"
sysroot="$p/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
test -d "$sysroot"
find -L "$sysroot/usr" -name 'unistd.h' -o -name 'libSystem*' > "$EVIDENCE/sdk-layout.txt"
cat "$EVIDENCE/sdk-layout.txt"
echo "SYSROOT=$sysroot" >> "$GITHUB_ENV"
;;
tinygo)
cd "$SOURCE"
arch=${TARGET%%-*}
make "sysroot-macos-$arch"
echo "SYSROOT=$SOURCE/sysroot-macos-$arch" >> "$GITHUB_ENV"
;;
osxcross)
set -euo pipefail
cd "$SOURCE"
# The upstream generator embeds Git commit and date in its outputs.
# Restore a real exact checkout instead of treating an archive as a Git repo.
git init -q
git remote add origin https://github.com/tpoechtrager/osxcross-open-sdk.git
git fetch --depth=1 origin 82b266db60eb0053012a1c7fc0230386f2cf88de
git reset --mixed FETCH_HEAD
test -z "$(git status --porcelain)"
# Upstream documents distro Clang on Ubuntu. Unlike a Nix
# host wrapper it can target Darwin without injected Linux headers.
export OPEN_SDK_CLANG=/usr/bin/clang
test -x "$OPEN_SDK_CLANG"
"$OPEN_SDK_CLANG" --version > "$EVIDENCE/compiler.txt"
# GitHub runners install versioned Clang packages, not necessarily
# the unversioned clang metapackage. Record the actual binary owner.
clang_binary=$(readlink -f "$OPEN_SDK_CLANG")
clang_package=$(dpkg-query -S "$clang_binary" | head -n 1 | sed 's/: .*//')
test -n "$clang_package"
dpkg-query -W "$clang_package" > "$EVIDENCE/host-clang-package.txt"
sha256sum "$clang_binary" | awk '{print $1}' >> "$EVIDENCE/host-clang-package.txt"
nix shell "$NIXPKGS#git" "$NIXPKGS#python3" "$NIXPKGS#perl" "$NIXPKGS#gnumake" "$NIXPKGS#flex" "$NIXPKGS#bison" "$NIXPKGS#llvmPackages_22.lld" "$NIXPKGS#llvmPackages_22.llvm" "$NIXPKGS#xz" "$NIXPKGS#gnutar" "$NIXPKGS#curl" "$NIXPKGS#coreutils" -c bash -euc '
  set -o pipefail
  bash make-open-sdk.sh --clang "$OPEN_SDK_CLANG" --core --macos 26.5 --tree-hash 2>&1 | tee "$EVIDENCE/generator.log"
' || {
  if [ -f build/build.log ]; then cp build/build.log "$EVIDENCE/generator-detail.log"; fi
  if [ -f build/stage-core/work/libsystem.errors ]; then
    cp build/stage-core/work/libsystem.errors "$EVIDENCE/libsystem.errors"
  fi
  exit 1
}
# The preceding command must succeed before inspecting the archive.
test -s "$EVIDENCE/generator.log"
mkdir "$RUNNER_TEMP/sysroot"
archives=(out/MacOSX26.5-open-core-sdk-*.tar.xz)
test "${#archives[@]}" = 1
tar -xf "${archives[0]}" -C "$RUNNER_TEMP/sysroot"
sysroot="$RUNNER_TEMP/sysroot/MacOSX26.5.sdk"
test -d "$sysroot"
nix hash path "$sysroot" > "$EVIDENCE/sysroot.narHash"
echo "SYSROOT=$sysroot" >> "$GITHUB_ENV"
;;
xenolith)
set -euo pipefail
cd "$SOURCE/runtime/toolchains/target-apple"
export SYSROOT="$RUNNER_TEMP/sysroot"
export SP_SYSNAME=iOS
if [[ "$TARGET" == *simulator ]]; then export SP_IOSSIM=1; fi
nix shell "$NIXPKGS#git" "$NIXPKGS#gnumake" "$NIXPKGS#python3" "$NIXPKGS#perl" "$NIXPKGS#unifdef" "$NIXPKGS#rsync" -c make -f open-sysroot.mk T_TARGET="$SYSROOT" all
find ../src/apple-oss -name .git -type d | sort | while read -r d; do printf '%s ' "${d%/.git}"; git -C "${d%/.git}" rev-parse HEAD; done > "$EVIDENCE/oss-revisions.txt"
echo "SYSROOT=$SYSROOT" >> "$GITHUB_ENV"
;;
puredarwin)
set -euo pipefail
p=$(nix build --no-link --print-out-paths --no-write-lock-file "$SDK_SOURCE#legacyPackages.x86_64-linux.toolchain.apple-sdk")
echo "$p" > "$EVIDENCE/package.txt"
echo "SYSROOT=$p/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk" >> "$GITHUB_ENV"
;;
scalino)
set -euo pipefail
arch=x86_64
if [[ "$TARGET" == arm64* ]]; then arch=aarch64; fi
export TRIPLE="$arch-apple-darwin"
expr='import ./ci/scalino-sdk.nix { source = builtins.getEnv "SDK_SOURCE"; triple = builtins.getEnv "TRIPLE"; }'
# Realise upstream fixed-output source jars via multiple mirrors;
# exact upstream names and lock hashes still identify every input.
printf '%s\n' "$expr" > "$EVIDENCE/mirror-expression.txt"
if ! nix build --impure --no-link --print-out-paths --expr "($expr).mirrors" > "$EVIDENCE/mirror-paths.txt"; then
  echo "Alternate Maven Central mirrors unavailable; continue with upstream fetches"
fi
p=""
for attempt in 1 2 3; do
  if p=$(nix build --impure --no-link --print-out-paths --expr "($expr).sysroot"); then break; fi
  echo "Scalino build attempt $attempt failed; retry pinned input once rate limit clears"
  p=""; sleep "$((attempt * 20))"
done
test -n "$p"
echo "$p" > "$EVIDENCE/package.txt"
header=$(find -L "$p" -path '*/usr/include/unistd.h' -print -quit)
test -n "$header"
echo "SYSROOT=${header%/usr/include/unistd.h}" >> "$GITHUB_ENV"
;;
*) echo "Unknown adapter step: $1" >&2; exit 2;;
esac
