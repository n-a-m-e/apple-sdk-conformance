#!/usr/bin/env bash
# Diagnostics only: strict comparisons remain the authoritative result.
set -euo pipefail
a=$1 b=$2 out=$3
mkdir -p "$out"
sha256sum "$a" "$b" > "$out/input-sha256.txt"
if cmp -s "$a" "$b"; then
  echo identical > "$out/status.txt"
  exit 0
fi
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
rc=0
timeout 600 nix shell "$nixpkgs#diffoscope" -c diffoscope --text "$out/difference.txt" --max-text-report-size 1000000 --timeout 120 "$a" "$b" > "$out/tool.log" 2>&1 || rc=$?
printf '%s\n' "$rc" > "$out/exit.txt"
case "$rc" in
  1) echo difference-reported;;
  0) echo raw-mismatch-not-explained;;
  *) echo diagnostic-incomplete;;
esac > "$out/status.txt"
cat "$out/status.txt"
