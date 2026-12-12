#!/usr/bin/env bash
# One runner executes a disjoint shard; replica 1 and 2 never share products.
set -euo pipefail
PLAN_SHA=$(sha256sum plan.json | cut -d' ' -f1)
export PLAN_SHA
bash scripts/check-run.sh
family="${1:?worker family required}"
case "$family:$SHARD" in reference:reference-*|candidate:candidate-*|regression:regression-*) ;; *) exit 2;; esac
case "$REPLICA" in 1|2) ;; *) exit 2;; esac
jq -e --arg s "$SHARD" '.shards[] | select(.id==$s)' plan.json > shard.json
mkdir -p shard-evidence
failed=0
while IFS= read -r id; do
  CASE_JSON=$(jq -ce --arg id "$id" --argjson replica "$REPLICA"     '(.cases[] | select(.id==$id)), (.regressionCases[] | select(.id==$id)) | .+{replica:$replica}' plan.json)
  export CASE_JSON
  if [ "$family" = regression ]; then
    case "$(jq -er .suite <<< "$CASE_JSON")" in
      upstream-macho) entry=scripts/upstream-lit.sh;;
      compiler-suite) entry=scripts/compiler-suite.sh;;
      classic-ld64) entry=scripts/ld64-regressions.sh;;
      *) exit 2;;
    esac
  else
    jq -e --arg family "$family" '(.suite == null) and (.reference == ($family == "reference"))' <<< "$CASE_JSON" >/dev/null
    if jq -e .official <<< "$CASE_JSON" >/dev/null; then entry=scripts/official-build.sh
    elif jq -e '.appDefinition.kind == "xcode-project"' <<< "$CASE_JSON" >/dev/null; then entry=scripts/project-build.sh
    else entry=scripts/build.sh; fi
  fi
  # Separate scratch/evidence for every case, no prior compiled object reuse.
  rm -rf evidence payload "$RUNNER_TEMP/macho-suite" "$RUNNER_TEMP/macho-exec"
  mkdir evidence
  cp run.json evidence/identity.json
  printf '%s\n' "$CASE_JSON" > evidence/case.json
  rc=0
  # Retain diagnostics for failed preparations and builds, not just their exit code.
  bash "$entry" 2>&1 | tee evidence/worker.log || rc=$?
  if [ "$rc" != 0 ]; then failed=1; fi
  printf '%s\n' "$rc" > evidence/worker.exit
  # Include status/failure evidence and every retained file, also for failed builds.
  (cd evidence && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
  mv evidence "shard-evidence/result-$id-$REPLICA"
done < <(jq -r '.caseIds[]' shard.json)
exit "$failed"
