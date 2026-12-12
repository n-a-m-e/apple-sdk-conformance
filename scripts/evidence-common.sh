#!/usr/bin/env bash
# Thin common verification operations. Callers own the provenance contract,
# missing/failed classifications and strict qualification policy.
# All comparisons are read-only and use standard GNU checksum/cmp tools.
verify_manifest() (
  root=$1; manifest=$2
  cd "$root" && test -s "$manifest" && sha256sum --strict -c "$manifest" "${@:3}"
)

manifest_covers() {
  # Accept normal GNU binary/text checksum records and optional ./ prefix.
  # Callers use only fixed literal filenames (payload.tar, evidence.json).
  awk -v file="$2" '{
    name=substr($0,67)
    if (name==file || name=="./" file) found=1
  } END {exit !found}' "$1"
}

verify_payload() {
  local root=$1
  test -s "$root/payload.tar" &&
    manifest_covers "$root/SHA256SUMS" payload.tar &&
    verify_manifest "$root" SHA256SUMS
}

