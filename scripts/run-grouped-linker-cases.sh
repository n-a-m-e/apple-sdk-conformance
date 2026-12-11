#!/usr/bin/env bash
# One runner per replica; cases share only the pinned input and host closure.
set -euo pipefail
test -n "${SHARED_LLVM_PATH:-}"
jq -e --arg target "$TARGET" --arg replica "$REPLICA" 'length>0 and all(.[]; .target==$target and (.replica|tostring)==$replica and .tool.kind=="patched-lld")' <<< "$CASES" >/dev/null
base_temp=$RUNNER_TEMP
mkdir -p grouped
rc=0
while IFS= read -r row; do
  tool=$(jq -er .tool.id <<< "$row")
  [[ "$tool" =~ ^[a-zA-Z0-9_-]+$ ]]
  test ! -e results
  started=$(date +%s)
  export TOOL_JSON=$(jq -c .tool <<< "$row")
  export RUNNER_TEMP="$base_temp/group-$tool"
  mkdir -p "$RUNNER_TEMP"
  if bash scripts/handmade-alternative-linkers.sh; then status=0; else status=$?; rc=1; fi
  mkdir -p results
  if [ -n "${SHARED_LLVM_SOURCE_RUN:-}" ]; then
    jq -n --arg run "$SHARED_LLVM_SOURCE_RUN" --arg commit "$SHARED_LLVM_SOURCE_COMMIT" --arg path "$SHARED_LLVM_PATH" '{run:$run,commit:$commit,path:$path}' > results/shared-linker-source.json
  fi
  EVIDENCE_ROOT=results EVIDENCE_SCHEMA=alternative-linker-v1 CONFIG="$row" REPLICA_ID="$REPLICA" bash scripts/record-evidence.sh
  mv results "grouped/alternative-$tool--$TARGET-$REPLICA"
  printf '%s\t%s\t%s\n' "$tool" "$status" "$(( $(date +%s) - started ))" >> "$base_temp/group-timing.tsv"
done < <(jq -c '.[]' <<< "$CASES")
cp "$base_temp/group-timing.tsv" group-timing.tsv
exit "$rc"
