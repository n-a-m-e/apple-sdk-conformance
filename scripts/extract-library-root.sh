#!/usr/bin/env bash
# A library tree is extracted once into an empty root per candidate and replica.
# Reusing a completed tree preserves read-only Nix SDK files and symlinks.
extract_library_root() {
  local archive=$1 dest=$2
  if [ ! -d "$dest" ]; then
    mkdir "$dest"
    if ! tar -xf "$archive" -C "$dest"; then
      return 1
    fi
  fi
}
