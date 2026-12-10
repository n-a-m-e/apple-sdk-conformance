#!/usr/bin/env bash
source scripts/handmade-toolchain-common.sh
mkdir -p inputs downloads
printf '%s\n' "$profile" > inputs/profile.json
nix eval --json --file handmade-c-toolchains.nix lanes | jq -c --arg t "$TARGET" '.[]|select(.target==$t)' > inputs/lanes.jsonl
# Prior verified open LLVM payload hashes are comparison gates only.
expected=a4427a39915614909185f70464698c799635b02b3c643e46dfcdb0e7fa1beedb
if [ "$lane" = simulator ]; then expected=8570ac13b848b4afb25c2f9c64d91f54811096860e68abc945a5780634032890; fi
prepare_one() (
  set -euo pipefail
  local_dummy=1
  sdk=$(jq -er .sdk <<< "$1"); run=$(jq -er .run <<< "$1"); artifact=$(jq -er .artifact <<< "$1")
  stage=$(jq -er .stage <<< "$1"); object=$(jq -er .object <<< "$1"); stub=$(jq -r .stub <<< "$1")
  d="inputs/$sdk"; src="downloads/$sdk"; mkdir -p "$d" "$src"
  gh run download "$run" -n "$artifact-$REPLICA" -D "$src"
  test "$(sha256sum "$src/$stage/payload.tar" | cut -d' ' -f1)" = "$expected"
  (cd "$src/$stage" && sha256sum -c SHA256SUMS)
  cp "$src/$object" "$d/main.o"
  printf '%s\n' "$1" > "$d/provenance.json"
  if [ -n "$stub" ]; then cp "$src/$stub" "$d/libSystem.tbd"; fi
  if [ "$sdk" = tinygo-macos ]; then
    tiny=$(nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.tinygo-macos.source)")
    printf '%s\n' "$tiny" > "$d/source.json"
    cp "$(jq -er .storePath <<< "$tiny")/src/x86_64/libSystem.s" "$d/libSystem.s"
  fi
  if [ "$sdk" = minidarwin ]; then
    tag=$(nix eval --raw --file sdks.nix candidates.minidarwin.release)
    name=$(nix eval --raw --file sdks.nix "candidates.minidarwin.releaseAssets.$arch.name")
    digest=$(nix eval --raw --file sdks.nix "candidates.minidarwin.releaseAssets.$arch.sha256")
    url=$(gh api "repos/microlift/minidarwin/releases/tags/$tag" | jq -er --arg n "$name" --arg h "sha256:$digest" '.assets[]|select(.name==$n and .digest==$h)|.browser_download_url')
    curl -fL --retry 3 "$url" -o "$src/release.tar.gz"
    echo "$digest  $src/release.tar.gz" | sha256sum -c -
    mkdir "$src/sysroot"
    tar -xf "$src/release.tar.gz" -C "$src/sysroot"
    h=$(find "$src/sysroot" -path '*/usr/include/unistd.h' -print -quit); test -n "$h"
    root="${h%/usr/include/unistd.h}"
    mkdir -p "$d/sysroot/usr"
    cp -a "$root/usr/lib" "$d/sysroot/usr/"
    chmod -R u+w "$d/sysroot"
    find "$d/sysroot/usr/lib" -type f -name '*.tbd' -print0 | while IFS= read -r -d '' f; do
      sed -E '/targets:|platform:/ {s/x86_64-macos/x86_64-ios-simulator/g; s/arm64-macos/arm64-ios/g; s/platform:[[:space:]]*macosx?$/platform: ios/;}' "$f" > "$f.tmp"
      mv "$f.tmp" "$f"
    done
    # Preserve the earlier original (binder absent) alternative too.
    cp "$src/apple-aligned.tbd" "$d/no-binder.tbd"
    printf '%s\n' "$digest" > "$d/release.sha256"
  fi
  (cd "$d" && sha256sum main.o libSystem.* > SHA256SUMS)
  echo ready > "$d/status.txt"
)
while IFS= read -r row; do
  sdk=$(jq -er .sdk <<< "$row")
  # Run the strict function in its own shell (not an if-condition, which
  # disables errexit in Bash functions). Preserve every failed lane.
  set +e
  (set -e; prepare_one "$row") > "downloads/$sdk.log" 2>&1
  rc=$?
  set -e
  mkdir -p "inputs/$sdk"
  cp "downloads/$sdk.log" "inputs/$sdk/prepare.log"
  if [ "$rc" != 0 ]; then echo "prepare-failed:$rc" > "inputs/$sdk/status.txt"; fi
  printf '%s %s\n' "$sdk" "$(cat "inputs/$sdk/status.txt")"
done < inputs/lanes.jsonl
