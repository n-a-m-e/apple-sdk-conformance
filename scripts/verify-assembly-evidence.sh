#!/usr/bin/env bash
# Verify newly emitted assembly artifacts before consuming candidate objects.
# Missing whole artifacts remain missing; present but inconsistent evidence fails.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
root=$1 family=$2
target_filter=$3 replica_filter=$4
case "$family" in retarget|research|linux-minimal|all) ;; *) exit 1;; esac
shopt -s nullglob
for d in "$root"/*; do
  [ -d "$d" ] || continue
  name=${d##*/}
  case "$name" in
    retarget-*--*-*) kind=retarget;;
    research-*--*-*) kind=research;;
    linux-minimal-*--*-*) kind=linux-minimal;;
    *) continue;;
  esac
  [[ "$family" = all || "$family" = "$kind" ]] || continue
  verify_envelope "$d" sdk-assembly-v1 "$replica_filter"
  jq -e --arg name "$name" --arg kind "$kind" --arg target "$target_filter" --arg replica "$replica_filter" '
    .replica==(.config.replica|tostring)
    and ($target=="" or .config.target==$target)
    and ($replica=="" or .replica==$replica)
    and $name==($kind+"-"+.config.sdk+"--"+.config.target+"-"+.replica)
  ' "$d/evidence.json" >/dev/null
  printf 'Verified %s\n' "$name"
done
