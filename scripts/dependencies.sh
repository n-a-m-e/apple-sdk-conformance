#!/usr/bin/env bash
# Native Nix resolves locked package outputs; Hestia supplies cached dependencies.
dependency_package() {
  local package="$1" output="${2:-out}"
  [[ "$package" =~ ^[a-z0-9][a-z0-9-]*$ && "$output" =~ ^[A-Za-z0-9_+-]+$ ]] || return 2
  mkdir -p "$RUNNER_TEMP/nix-dependency-roots"
  nix build --no-update-lock-file --out-link "$RUNNER_TEMP/nix-dependency-roots/$package-$output" \
    --print-out-paths "path:$PWD#$package^$output"
}

# Source closure is a native Nix dependency. Retain the actual source NAR hash,
# not the linkFarm wrapper hash, and never copy the source into evidence.
dependency_source() {
  local key="$1" uri="$2" record="$3" root hash
  root=$(dependency_package "source-$key") || return
  root=$(realpath "$root/source") || return
  test -d "$root" || return
  hash=$(nix hash path "$root") || return
  jq -n --arg storePath "$root" --arg hash "$hash" --arg uri "$uri" \
    '{storePath:$storePath,hash:$hash,uri:$uri}' > "$record" || return
  printf '%s\n' "$root"
}
