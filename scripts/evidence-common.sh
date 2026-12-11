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

# The JSON is the portable representation of the Nix-validated contract registry.
same_contract() {
  local kind id=$1 a=$2 b=$3 parameter=${4:-} contract f
  local registry="$(dirname "${BASH_SOURCE[0]}")/../ci/comparison-contracts.json"
  contract=$(jq -ce --arg id "$id" '.contracts[$id] | select(. != null)' "$registry") || return 1
  if [[ "$parameter" != "" && ! "$parameter" =~ ^[a-zA-Z0-9_-]+$ ]]; then return 1; fi
  local required optional
  required=$(jq -er '.required | join("\n")' <<< "$contract") || return 1
  optional=$(jq -er '.optional | join("\n")' <<< "$contract") || return 1
  for kind in required optional; do
    local list
    if [ "$kind" = required ]; then list=$required; else list=$optional; fi
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      if [[ "$f" == *'@parameter@'* && -z "$parameter" ]]; then return 1; fi
      f=${f//@parameter@/$parameter}
      if [ "$kind" = required ]; then same_files "$a" "$b" "$f" || return 1
      else same_optional_files "$a" "$b" "$f" || return 1; fi
    done <<< "$list"
  done
}

verify_payload_pair() {
  verify_payload "$1" && verify_payload "$2"
}

# GitHub run identity is separate from artifact/payload checks. The empty
# commit option is retained only for the legacy explicit snapshot interface.
# Validate the same policy against either a live API record or the centrally
# resolved projection. A worker with a supplied manifest must never fall back.
verify_source_record() {
  local run=$1 commit=$2 allow=${3:-false}
  [[ "$run" =~ ^[0-9]+$ && ( -z "$commit" || "$commit" =~ ^[a-f0-9]{40}$ ) && ( "$allow" = false || "$allow" = true ) ]] || return 1
  jq -e --arg run "$run" --arg repo "$GITHUB_REPOSITORY" --arg commit "$commit" --arg allow "$allow" '
      (.id|tostring)==$run and .head_repository.full_name==$repo and .head_branch=="main"
      and (.head_sha|type)=="string" and (.head_sha|test("^[a-f0-9]{40}$"))
      and ($commit=="" or .head_sha==$commit)
      and (.status=="completed" or $allow=="true")
    ' >/dev/null
}

source_manifest_record() {
  local run=$1
  jq -ce --arg repo "$GITHUB_REPOSITORY" --arg run "$GITHUB_RUN_ID" --arg sha "$GITHUB_SHA" --arg source "$run" '
    select(.schemaVersion==1 and .repository==$repo and .consumerRun==$run and .consumerCommit==$sha)
    | [.sources[]|select((.id|tostring)==$source)]
    | select(length==1) | .[0]
  ' <<< "$SOURCE_MANIFEST"
}

verify_source_run() {
  local run=$1 commit=$2 allow=${3:-false} source_json
  [[ "$run" =~ ^[0-9]+$ && ( -z "$commit" || "$commit" =~ ^[a-f0-9]{40}$ ) && ( "$allow" = false || "$allow" = true ) ]] || return 1
  if [ "${SOURCE_MANIFEST+x}" = x ]; then
    source_json=$(source_manifest_record "$run") || return 1
  else
    source_json=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run") || return 1
  fi
  verify_source_record "$run" "$commit" "$allow" <<< "$source_json"
}

verify_pinned_run() {
  test -n "$2" && verify_source_run "$@"
}

# Download exactly the requested artifact from a verified same-repository run.
# gh preserves the existing name/pattern extraction semantics.
download_pinned_artifact() {
  local run=$1 commit=$2 mode=$3 selector=$4 dest=$5
  case "$mode" in name|pattern) ;; *) return 1;; esac
  local allow=${6:-false}
  test -n "$selector" && test -n "$dest" && verify_pinned_run "$run" "$commit" "$allow" || return 1
  if [ "${SOURCE_MANIFEST+x}" = x ]; then
    python3 "$(dirname "${BASH_SOURCE[0]}")/historical-artifacts.py" download "$run" "$commit" "$mode" "$selector" "$dest" "$allow"
  else
    gh run download "$run" --repo "$GITHUB_REPOSITORY" "--$mode" "$selector" --dir "$dest"
  fi
}

# Python callers use the same GNU-backed verifier; sourcing does not dispatch.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  command=$1
  shift
  case "$command" in
    verify_manifest|verify_payload|same_contract) "$command" "$@";;
    *) exit 2;;
  esac
fi
