#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$EVIDENCE_ROOT"
jq -n --arg schema "$EVIDENCE_SCHEMA" --argjson config "$CONFIG" --arg commit "$GITHUB_SHA" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" --arg job "$GITHUB_JOB" --arg runner "$RUNNER_OS/$RUNNER_ARCH" --arg image "$RUNNER_OS" --arg imageVersion "${ImageVersion:-}" --arg replica "$REPLICA_ID" '{schema:$schema,config:$config,commit:$commit,run:$run,attempt:$attempt,job:$job,runner:$runner,replica:$replica,image:$image,imageVersion:$imageVersion}' > "$EVIDENCE_ROOT/evidence.json"
manifest=$(mktemp)
trap 'rm -f "$manifest"' EXIT
(cd "$EVIDENCE_ROOT" && find . -mindepth 1 \( -name '.*' -prune \) -o \( -type f ! -name evidence.sha256 -print0 \) | LC_ALL=C sort -z | xargs -0 sha256sum) > "$manifest"
mv "$manifest" "$EVIDENCE_ROOT/evidence.sha256"
