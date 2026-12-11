#!/usr/bin/env bash
# Sourced by original diagnostic routes; preserve exact tool and application inputs.
nix eval --json --file minimal-build-profiles.nix handmade > evidence/profile.json
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
for pkg in $(jq -er .llvm.clang evidence/profile.json) $(jq -er .llvm.lld evidence/profile.json) $(jq -er .llvm.llvm evidence/profile.json) coreutils gnutar; do
  p=$(nix build --no-link --print-out-paths "$nixpkgs#$pkg")
  export PATH="$p/bin:$PATH"
  printf '%s %s\n' "$pkg" "$p" >> evidence/tools.txt
done
nix flake prefetch --json "$(nix eval --raw --file minimal-references.nix refs.handmade-c.source)" > evidence/application.json
app=$(jq -er .storePath evidence/application.json)
