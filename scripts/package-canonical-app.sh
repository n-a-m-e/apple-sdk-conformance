#!/usr/bin/env bash
# Canonical archive only; caller retains architecture, signature and provenance checks.
set -euo pipefail
profile=$1 bundle=$2 out=$3
test -d "$bundle"
test -f "$bundle/Info.plist"
tarflags=()
while IFS= read -r f; do tarflags+=("$f"); done < <(jq -r '.tarFlags[]' "$profile")
test "${#tarflags[@]}" -gt 0
tar "${tarflags[@]}" -cf "$out/payload.tar" -C "$(dirname "$bundle")" "$(basename "$bundle")"
(cd "$out" && sha256sum payload.tar > SHA256SUMS)
