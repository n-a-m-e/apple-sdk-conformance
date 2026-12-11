#!/usr/bin/env bash
# Verify a saved plan by reevaluating its exact trusted repository revision.
set -euo pipefail
run=$1
out=$2
[[ "$run" =~ ^[0-9]+$ ]]
mkdir -p "$out"
gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" | jq -e --arg repo "$GITHUB_REPOSITORY" 'select(.head_repository.full_name==$repo and .head_branch=="main" and .path==".github/workflows/experiment-execution.yml" and .status=="completed")' > "$out/source.json"
commit=$(jq -er .head_sha "$out/source.json")
work="$RUNNER_TEMP/plan-replay-$run"
mkdir -p "$work"
gh run download "$run" -n experiment-inventory -D "$work/saved"
export SAVED_PLAN="$work/saved/resolved-plan.json"
test "$(jq -er .sourceCommit "$SAVED_PLAN")" = "$commit"
git fetch --no-tags --depth=1 origin "$commit"
git worktree add --detach "$work/source" "$commit"
(cd "$work/source" && nix eval --impure --json --expr 'let p = builtins.fromJSON (builtins.readFile (builtins.getEnv "SAVED_PLAN")); in import ./ci/resolved-case-plan.nix { inherit (p) selections sourceCommit selectionMode; }') > "$out/resolved-plan.json"
cmp "$SAVED_PLAN" "$out/resolved-plan.json"
git worktree remove "$work/source"
echo "Exact resolved plan replay verified for $commit; no builds executed." | tee -a "$GITHUB_STEP_SUMMARY"
