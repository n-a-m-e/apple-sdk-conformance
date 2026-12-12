#!/usr/bin/env bash
# Compare fresh independently built unsigned applications.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
a="evidence/official-$GITHUB_RUN_ATTEMPT-$REFERENCE-1"
b="evidence/official-$GITHUB_RUN_ATTEMPT-$REFERENCE-2"
for r in 1 2; do
  d="evidence/official-$GITHUB_RUN_ATTEMPT-$REFERENCE-$r"
  jq -e --arg commit "$GITHUB_SHA" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" --arg ref "$REFERENCE" --arg replica "$r" '. == {commit:$commit,run:$run,attempt:$attempt,reference:$ref,replica:$replica}' "$d/identity.json"
  verify_manifest "$d" evidence.sha256 --quiet
  for file in identity.json build.exit SHA256SUMS declared-inputs.txt metadata-check.txt host-tools.txt source-identity.txt environment.txt; do
    manifest_covers "$d/evidence.sha256" "$file"
  done
  test "$(cat "$d/build.exit")" = 0
  verify_payload "$d"
done
{
  echo "## $REFERENCE — independent Xcode applications"
  for file in source-identity.txt declared-inputs.txt metadata-check.txt payload.tar; do
    if cmp -s "$a/$file" "$b/$file"; then
      echo "$file: identical"
    else
      echo "$file: DIFFERENT"
    fi
  done
  if ! cmp -s "$a/environment.txt" "$b/environment.txt"; then
    echo "Actual environments differ:"
    diff -u "$a/environment.txt" "$b/environment.txt" || true
  else
    echo "Recorded environments match; cross-version independence is not established."
  fi
} >> "$GITHUB_STEP_SUMMARY"
for file in source-identity.txt declared-inputs.txt metadata-check.txt payload.tar; do
  cmp "$a/$file" "$b/$file"
done
case "$REFERENCE" in
  padmint) cmp "$a/PadMint-ios-unsigned.ipa" "$b/PadMint-ios-unsigned.ipa";;
  day-showcase) cmp "$a/Day-Showcase-ios-unsigned.ipa" "$b/Day-Showcase-ios-unsigned.ipa";;
esac
