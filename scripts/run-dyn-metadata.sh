#!/usr/bin/env bash
# Thin adapter to the unmodified upstream Dyn Mach-O writer. Signed output.
set -euo pipefail
source scripts/evidence-common.sh
mkdir -p evidence
pin=$(nix eval --raw --file sdks.nix candidates.dyn-ios.source)
nix flake prefetch --json "$pin" > evidence/source.json
src=$(jq -er .storePath evidence/source.json)
# Upstream public API; no Mach-O writing code in this repository.
cat > "$RUNNER_TEMP/dyn-link.c" <<'C'
#include "link_macho.h"
int main(int argc, char **argv) {
    if (argc < 4) return 2;
    DynMachOOptions options = {.entry="_main", .platform=2, .minimum=17u << 16};
    return dyn_link_macho((const char *const *)(argv+2), (size_t)(argc-2), argv[1], &options);
}
C
cc --version > evidence/host-compiler.txt
cc -std=c11 -D_POSIX_C_SOURCE=200809L -D_DARWIN_C_SOURCE -O2 -I"$src/src" "$RUNNER_TEMP/dyn-link.c" "$src/src/link_macho.c" -o "$RUNNER_TEMP/dyn-link"
uname -a > evidence/host.txt
target=arm64-apple-ios17.0
download_pinned_artifact 48550211021 f88000286d5e81fb15c8dac8ee1765d3c2fec4c5 name "sdk-inputs-$target-$REPLICA" inputs/prepared
prepared="$PWD/inputs/prepared/minidarwin"
(cd "$prepared" && sha256sum -c SHA256SUMS)
test "$(cat "$prepared/status.txt")" = ready
cp "$prepared/main.o" evidence/main.o
cp "$prepared/libSystem.tbd" evidence/public-libSystem.tbd
(cd evidence && sha256sum main.o public-libSystem.tbd > inputs.sha256)
for mode in public public-companions official; do
  if [ "$mode" = official ] && [ "$(uname -s)" != Darwin ]; then continue; fi
  if [ "$mode" = official ]; then
    nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
    bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
    root=$(xcrun --sdk iphoneos --show-sdk-path)
    xcrun --sdk iphoneos --show-sdk-version > evidence/sdk-version.txt
    stub="$root/usr/lib/libSystem.tbd"
  else
    stub="$prepared/libSystem.tbd"
  fi
  out="$PWD/evidence/$mode"; mkdir -p "$out"
  args=("$stub")
  if [ "$mode" = public-companions ]; then
    # Only existing public SDK files, no inferred or synthesized symbol exports.
    while IFS= read -r f; do
      if grep -Eq '___stack_chk_(fail|guard)([^[:alnum:]_]|$)' "$f"; then
        args+=("$f")
        printf '%s\n' "${f#"$prepared/"}" >> "$out/companion-paths.txt"
        sha256sum "$f" | awk '{print $1}' >> "$out/companion-digests.txt"
      fi
    done < <(find "$prepared/sysroot" -type f -name '*.tbd' | LC_ALL=C sort)
  fi
  rc=0
  "$RUNNER_TEMP/dyn-link" "$out/handmade-ios" "$prepared/main.o" "${args[@]}" > "$out/link.log" 2>&1 || rc=$?
  echo "$rc" > "$out/link.exit"
  if [ "$rc" = 0 ] && [ -s "$out/handmade-ios" ]; then
    (cd "$out" && sha256sum handmade-ios > SHA256SUMS)
  else cat "$out/link.log"; fi
done
