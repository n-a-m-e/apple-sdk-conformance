#!/usr/bin/env bash
set -euo pipefail
umask 022
# Sourced by the focused toolchain experiments. No binary modification.
profile=$(nix eval --json --file minimal-build-profiles.nix handmade)
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
lane=device; platform=ios
if [[ "$TARGET" == *simulator ]]; then lane=simulator; platform=ios-simulator; fi
arch=${TARGET%%-*}
deployment=$(jq -er .deploymentVersion <<< "$profile")
sdkversion=$(jq -er .sdkVersion <<< "$profile")
test "$TARGET" = "$(jq -er ".targets.$lane" <<< "$profile")"
flags=(); metadata=(); unsigned=(); tarflags=()
while IFS= read -r f; do flags+=("$f"); done < <(jq -r '.flags[]' <<< "$profile")
while IFS= read -r f; do metadata+=("$f"); done < <(jq -r '.metadataFlags[]' <<< "$profile")
while IFS= read -r f; do unsigned+=("$f"); done < <(jq -r '.unsignedFlags[]' <<< "$profile")
while IFS= read -r f; do tarflags+=("$f"); done < <(jq -r '.tarFlags[]' <<< "$profile")
for pkg in coreutils gnutar; do
  p=$(nix build --no-link --print-out-paths "$nixpkgs#$pkg")
  export PATH="$p/bin:$PATH"
done
appjson=$(nix flake prefetch --json "$(nix eval --raw --file minimal-references.nix refs.handmade-c.source)")
app=$(jq -er .storePath <<< "$appjson")
sourcehash=$(jq -er .hash <<< "$appjson")
same() { if [ ! -f "$1" ] || [ ! -f "$2" ]; then echo missing; elif cmp -s "$1" "$2"; then echo identical; else echo different; fi; }
package() {
  local d="$1"
  chmod 755 "$d/handmade-ios.app/handmade-ios" || return 1
  chmod 644 "$d/handmade-ios.app/Info.plist" || return 1
  "$objdump" --macho --private-headers "$d/handmade-ios.app/handmade-ios" > "$d/macho.txt" || return 1
  if grep -q LC_CODE_SIGNATURE "$d/macho.txt"; then echo "Unexpected signed output"; return 1; fi
  if [ "$lane" = simulator ]; then grep -Eiq 'IOSSIMULATOR|iOS Simulator|platform[[:space:]]+7' "$d/macho.txt" || return 1; else grep -Eiq 'platform[[:space:]]+(IOS|2)([[:space:]]|$)' "$d/macho.txt" || return 1; fi
  tar "${tarflags[@]}" -cf "$d/payload.tar" -C "$d" handmade-ios.app || return 1
  (cd "$d" && sha256sum payload.tar > SHA256SUMS)
}
diagnose() {
  local d="$1"
  local exe="$d/handmade-ios.app/handmade-ios"
  "$objdump" --macho --unwind-info "$exe" > "$d/unwind.txt" 2>&1 || true
  "$objdump" --macho --bind --lazy-bind --indirect-symbols "$exe" > "$d/bindings.txt" 2>&1 || true
  "$objdump" --macho --disassemble "$exe" > "$d/instructions.txt" 2>&1 || true
  "$nm" -m "$exe" > "$d/symbols.txt" 2>&1 || true
  grep -E 'cmd LC_|uuid |nsyms |nundefsym |strsize |vmsize |filesize |sectname |reserved1 ' "$d/macho.txt" > "$d/structure.txt" || true
}
