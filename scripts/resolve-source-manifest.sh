#!/usr/bin/env bash
# Resolve once per unique historical run. Stdout is only the verified manifest.
# Explicit frozen historical selections may be reused across workflows.
# No credentials or artifact contents in job outputs.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
requests=$(jq -ce '
  select(type=="array" and length>0)
  | select(all(.[]; (.run|type)=="string" and (.run|test("^[0-9]+$"))
      and (.commit|type)=="string" and (.commit|test("^([a-f0-9]{40})?$"))
      and ((has("allowInProgress")|not) or (.allowInProgress|type)=="boolean")
      and ((has("workflowPath")|not) or ((.workflowPath|type)=="string" and (.workflowPath|length)>0))
      and (((has("mode")|not) and (has("selector")|not)) or ((.mode=="name" or .mode=="pattern") and (.selector|type)=="string" and (.selector|length)>0))
      and (.commit!="" or (.allowInProgress==true and (.workflowPath|type)=="string" and (.workflowPath|length)>0))))
' "$1")
frozen=$(python3 "$(dirname "${BASH_SOURCE[0]}")/historical-artifacts.py" frozen-sources "$1")
sources='[]'
while IFS= read -r run; do
  if jq -e --arg run "$run" 'has($run)' <<< "$frozen" >/dev/null; then
    record=$(jq -ce --arg run "$run" '.[$run]' <<< "$frozen")
  else
    record=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" |
      jq -ce '{id,head_repository:{full_name:.head_repository.full_name},head_branch,head_sha,status,conclusion,path,run_attempt}')
  fi
  # Validate every requested policy, not just the least restrictive one.
  while IFS= read -r request; do
    commit=$(jq -r .commit <<< "$request")
    allow=$(jq -r '.allowInProgress // false' <<< "$request")
    verify_source_record "$run" "$commit" "$allow" <<< "$record"
    path=$(jq -r '.workflowPath // ""' <<< "$request")
    if [ -n "$path" ]; then
      jq -e --arg path "$path" '.path==$path' <<< "$record" >/dev/null
    fi
  done < <(jq -c --arg run "$run" '.[]|select(.run==$run)' <<< "$requests")
  sources=$(jq -c --argjson record "$record" '. + [$record]' <<< "$sources")
done < <(jq -r 'map(.run)|unique[]' <<< "$requests")
jq -cn --arg repo "$GITHUB_REPOSITORY" --arg run "$GITHUB_RUN_ID" --arg sha "$GITHUB_SHA" --arg attempt "${GITHUB_RUN_ATTEMPT:-1}" --argjson requests "$requests" --argjson sources "$sources" '
  {schemaVersion:1,repository:$repo,consumerRun:$run,consumerCommit:$sha,consumerAttempt:$attempt,
   requestCount:($requests|length),uniqueRunCount:($sources|length),sources:$sources}
' | python3 "$(dirname "${BASH_SOURCE[0]}")/historical-artifacts.py" resolve "$1"
