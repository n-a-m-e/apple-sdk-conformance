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
  nix eval --no-update-lock-file --json "path:$PWD#lib.registry.$family.$id"
}
pinned_nixpkgs() { nix eval --raw --file sdks.nix nixpkgs; }

# Use exactly the locked flake packages prepared by Hestia.
dependency_package() {
  local name="$1" package="$2"
  [[ "$package" =~ ^[a-z0-9][a-z0-9-]*$ ]] || return 2
  dependency_build "$name" --no-update-lock-file "path:$PWD#$package"
}

# Source closure is a native Nix dependency. Retain the actual source NAR hash,
# not the linkFarm wrapper hash, and never copy the source into evidence.
dependency_source() {
  local key="$1" uri="$2" record="$3" root hash
  root=$(dependency_package "source-$key" "source-$key") || return
  root=$(realpath "$root/source") || return
  test -d "$root" || return
  hash=$(nix hash path "$root") || return
  jq -n --arg storePath "$root" --arg hash "$hash" --arg uri "$uri" \
    '{storePath:$storePath,hash:$hash,uri:$uri}' > "$record" || return
  printf '%s\n' "$root"
}
