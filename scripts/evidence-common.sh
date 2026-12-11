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

verified_build() {
  test -f "$1/build.exit" && test "$(cat "$1/build.exit")" = 0 &&
    verify_payload "$1" >&2
}

# Preserve callers' distinct missing classifications.
same() {
  if [ ! -f "$1" ] || [ ! -f "$2" ]; then printf '%s\n' "${3:-missing}"
  elif cmp -s "$1" "$2"; then printf 'identical\n'
  else printf 'different\n'; fi
}

same_files() {
  local a=$1 b=$2 f
  shift 2
  for f in "$@"; do
    test -f "$a/$f" && test -f "$b/$f" && cmp -s "$a/$f" "$b/$f" || return 1
  done
}

same_optional_files() {
  local a=$1 b=$2 f
  shift 2
  for f in "$@"; do
    if [ -e "$a/$f" ] || [ -e "$b/$f" ]; then
      same_files "$a" "$b" "$f" || return 1
    fi
  done
}

verify_envelope() {
  local root=$1 schema=$2 replica=$3
  test -f "$root/evidence.json" &&
    manifest_covers "$root/evidence.sha256" evidence.json &&
    verify_manifest "$root" evidence.sha256 --quiet &&
    jq -e --arg schema "$schema" --arg run "$GITHUB_RUN_ID" --arg commit "$GITHUB_SHA" --arg replica "$replica" '
      .schema==$schema and .run==$run and .commit==$commit
      and ($replica=="" or .replica==$replica)
    ' "$root/evidence.json" >/dev/null
}

# Python callers use the same GNU-backed verifier; sourcing does not dispatch.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  command=$1
  shift
  case "$command" in
    verify_manifest|verify_payload) "$command" "$@";;
    *) exit 2;;
  esac
fi
