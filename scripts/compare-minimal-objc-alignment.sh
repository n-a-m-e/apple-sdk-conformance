#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
a=evidence/objc-alignment-1; b=evidence/objc-alignment-2
same_contract objc-alignment "$a" "$b"
verify_payload_pair "$a" "$b"
cat "$a/result.txt" | tee -a "$GITHUB_STEP_SUMMARY"
for app in handmade-c bazel-minimal; do
  printf '%s runtime replicas: %s / %s\n' "$app" "$(cat "$a/runtime/$app.exit")" "$(cat "$b/runtime/$app.exit")" | tee -a "$GITHUB_STEP_SUMMARY"
done
echo 'Version-aligned iSim input diagnostic; not unmodified SDK or default Xcode equivalence.' >> "$GITHUB_STEP_SUMMARY"
