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
