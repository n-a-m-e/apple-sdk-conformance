#!/usr/bin/env bash
# Compatibility entry point, preserves existing metadata contract.
set -euo pipefail
case "$1" in arm64|x86_64) ;; *) exit 1;; esac
exec bash scripts/resolve-prepared-sdk.sh minidarwin "$1" "$2"
