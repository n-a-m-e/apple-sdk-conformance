#!/usr/bin/env bash
set -euo pipefail
sha=$(sha256sum plan.json | cut -d' ' -f1)
jq -e --arg commit "$GITHUB_SHA" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" --arg plan "$sha" '. == {commit:$commit,run:$run,attempt:$attempt,plan:$plan}' run.json
