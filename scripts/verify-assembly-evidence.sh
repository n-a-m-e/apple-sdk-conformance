#!/usr/bin/env bash
# Verify newly emitted assembly artifacts before consuming candidate objects.
# Missing whole artifacts remain missing; present but inconsistent evidence fails.
set -euo pipefail
root=$1 family=$2
target_filter=$3 replica_filter=$4
case "$family" in retarget|research|linux-minimal|all) ;; *) exit 1;; esac
shopt -s nullglob
for d in "$root"/*; do
  [ -d "$d" ] || continue
  name=@${d##*/}
  case "$name" in
    retarget-*--*-*) kind=retarget;;
    research-*--*-*) kind=research;;
    linux-minimal-*--*-*) kind=linux-minimal;;
    *) continue;;
  esac
  [[ "$family" = all || "$family" = "$kind" ]] || continue
  test -f "$d/evidence.json"
  test -s "$d/evidence.sha256"
  jq -e --arg name "$name" --arg kind "$kind" --arg target "$target_filter" --arg replica "$replica_filter" --arg run "$GITHUB_RUN_ID" --arg commit "$GITHUB_SHA" '
    .schema=="sdk-assembly-v1" and .run==$run and .commit==$commit
    and .replica==(.config.replica|tostring)
    and ($target=="" or .config.target==$target)
    and ($replica=="" or .replica==$replica)
    and $name==($kind+"-"+.config.sdk+"--"+.config.target+"-"+.replica)
  ' "$d/evidence.json" >/dev/null
  (cd "$d" && sha256sum -c evidence.sha256 --quiet)
  printf 'Verified %s\n' "$name"
done
