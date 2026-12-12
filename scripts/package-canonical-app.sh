#!/usr/bin/env bash
# One canonical archive format for every measured payload.
# Preserve all inner bytes, modes, names and symlinks.
set -euo pipefail
entry=$1 output=$2
test -e "$entry"
tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
  -cf "$output" -C "$(dirname "$entry")" "$(basename "$entry")"
