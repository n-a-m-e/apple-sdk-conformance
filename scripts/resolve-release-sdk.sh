#!/usr/bin/env bash
# Compatibility entry point, preserves existing metadata contract.
set -euo pipefail
case "$1" in ravynos|isim|touchhle) ;; *) exit 1;; esac
exec bash scripts/resolve-prepared-sdk.sh "$1" x86_64 "$2"
