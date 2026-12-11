#!/usr/bin/env bash
# One interface for original headers, explicit SDK assembly and stub linking.
# Never source generated files as commands or use other SDKs as a fallback.
set -euo pipefail
contract=$(nix eval --json --file ci/sdk-adapters.nix research)
mode=${MODE:?}
mapfile -t stages < <(jq -r --arg mode "$mode" '. as $c | .stageOrder[] | $c.stages[.] | select(.modes|index($mode)!=null) | .script' <<< "$contract")
if [ "${1:-}" = --plan ]; then
  printf '%s\n' "${stages[@]}"
  exit 0
fi
while read -r var; do test -n "${!var}"; done < <(jq -r '.inputs[]' <<< "$contract")
test -d source
test -d evidence
for stage in "${stages[@]}"; do
  [[ "$stage" =~ ^scripts/research/[a-z-]+\.sh$ ]]
  test -f "$stage"
  echo "::group::$stage"
  bash -e "$stage"
  echo '::endgroup::'
done
