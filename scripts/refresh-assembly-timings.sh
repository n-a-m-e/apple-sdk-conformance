#!/usr/bin/env bash
# Recompute a bounded recent timing dataset when a shard plan is requested.
# Only successful main workflow runs and successful individual SDK jobs qualify.
set -euo pipefail
family=$1
explicit=$2
case "$family" in research|retarget) ;; *) exit 1;; esac
mkdir -p timing
if [ -n "$explicit" ]; then
  [[ "$explicit" =~ ^[0-9]+$ ]]
  printf '%s\n' "$explicit" > timing/run-ids.txt
else
  for workflow in "sharded-sdk-$family.yml" experiment-execution.yml shared-ci-smoke.yml; do
    gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow/runs?branch=main&status=success&per_page=2" | jq -r '.workflow_runs[].id'
  done | sort -un > timing/run-ids.txt
fi
echo '[]' > timing/jobs.json
while read -r id; do
  [ -n "$id" ] || continue
  gh api "repos/$GITHUB_REPOSITORY/actions/runs/$id" | jq -e --arg repo "$GITHUB_REPOSITORY" '.head_repository.full_name==$repo and .head_branch=="main" and .status=="completed" and .conclusion=="success"' >/dev/null
  gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/actions/runs/$id/jobs?per_page=100" > "timing/$id.json"
  jq -s 'add' timing/jobs.json "timing/$id.json" > timing/merged.json
  mv timing/merged.json timing/jobs.json
done < timing/run-ids.txt
python3 scripts/assembly-timing-weights.py "$family" < timing/jobs.json > weights.json
jq -e 'type=="object" and all(.[]; type=="number" and .>0)' weights.json
printf 'Measured %s lanes from %s successful source runs\n' "$(jq length weights.json)" "$(wc -l < timing/run-ids.txt)" | tee -a "$GITHUB_STEP_SUMMARY"
