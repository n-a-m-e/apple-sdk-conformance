#!/usr/bin/env bash
# Keep only dependency derivations rooted during Linux cache GC. No app products.
dependency_build() {
  local name="$1"
  shift
  if [ "$(uname -s)" = Linux ]; then
    mkdir -p "$RUNNER_TEMP/nix-dependency-roots"
    nix build --out-link "$RUNNER_TEMP/nix-dependency-roots/$name" --print-out-paths "$@"
  else
    nix build --no-link --print-out-paths "$@"
  fi
}

# Common pinned dependency and registry evaluation for both application and lit workers.
registry_json() {
  local family="$1" id="$2"
  nix eval --impure --json --expr "(import ./ci/registry.nix {}).$family.$id"
}
pinned_nixpkgs() { nix eval --raw --file sdks.nix nixpkgs; }
