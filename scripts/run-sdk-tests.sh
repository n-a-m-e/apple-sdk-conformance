#!/usr/bin/env bash
# Uniform prepared SDK execution interface; retain distinct evidence semantics.
set -euo pipefail
family=$1
mode=${2:-direct}
case "$family" in research|retarget|minimal) ;; *) exit 1;; esac
contract=$(nix eval --json --file ci/sdk-adapters.nix "$family")
executor=$(jq -er .executor <<< "$contract")
case "$executor" in scripts/research/run-adapter.sh|scripts/handmade-retarget-execute.sh|scripts/minimal-linux-execute.sh) ;; *) exit 1;; esac
if [ "$family" = research ]; then export EVIDENCE="$PWD/evidence"; fi
while read -r var; do test -n "${!var}"; done < <(jq -r '.inputs[]' <<< "$contract")
test -d "$EVIDENCE"
bash scripts/verify-sdk-preparation.sh "$family"
if [ "$mode" = auto ]; then
  if jq -e --arg sdk "$SDK" --arg target "$TARGET" 'any(.lit[]; .sdk==$sdk and ((.target // $target)==$target))' <<< "$contract" >/dev/null; then mode=lit; else mode=direct; fi
fi
printf '%s\n' "$mode" > "$EVIDENCE/test-execution-mode.txt"
if [ "$mode" = direct ]; then exec bash "$executor"; fi
test "$mode" = lit
export FRESH_LIT_ROOT="$RUNNER_TEMP/lit-fresh-$family"
export SDK_TEST_FAMILY="$family"
export SDK_TEST_EXECUTOR="$executor"
mkdir -p "$FRESH_LIT_ROOT"
lit=$(nix build --no-link --print-out-paths "$NIXPKGS#python3Packages.lit")/bin/lit
rc=0
"$lit" -v -j 1 --output "$EVIDENCE/fresh-lit-results.json" --xunit-xml-output "$EVIDENCE/fresh-lit-results.xml" --time-tests tests/fresh-sdk || rc=$?
# A successful research harness may record a failed compiler probe. Keep that
# evidence visible in job logs without changing the historical exit semantics.
if [ "$family" = research ] && [ -f "$EVIDENCE/result.txt" ]; then
  cat "$EVIDENCE/result.txt"
  if [ -f "$EVIDENCE/compile.exit" ] && [ "$(cat "$EVIDENCE/compile.exit")" != 0 ] && [ -f "$EVIDENCE/compile.log" ]; then
    echo 'Original compiler diagnostics (research probe, not SDK qualification):'
    grep -E 'error:|fatal error:' "$EVIDENCE/compile.log" || true
  fi
fi
# A separate lit invocation observes completed Handmade C stages, even if
# a later stage or another application failed. No inter-test ordering.
if [ "$family" = minimal ] && jq -e '.order | index("handmade-c") != null' "$PLAN" >/dev/null; then
  export FRESH_STAGE_EVIDENCE="$EVIDENCE/handmade-c"
  export FRESH_STAGE_ROOT="$RUNNER_TEMP/lit-fresh-stages"
  mkdir -p "$FRESH_STAGE_ROOT"
  stage_rc=0
  "$lit" -v -j 3 --output "$EVIDENCE/fresh-stage-results.json" --xunit-xml-output "$EVIDENCE/fresh-stage-results.xml" tests/fresh-sdk-stages || stage_rc=$?
  if [ "$stage_rc" != 0 ]; then rc=1; fi
fi
exit "$rc"
