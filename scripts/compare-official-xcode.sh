#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
a="evidence/official-$GITHUB_RUN_ATTEMPT-$REFERENCE-1"
b="evidence/official-$GITHUB_RUN_ATTEMPT-$REFERENCE-2"
for r in 1 2; do
  d="evidence/official-$GITHUB_RUN_ATTEMPT-$REFERENCE-$r"
  jq -e --arg commit "$GITHUB_SHA" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" --arg ref "$REFERENCE" --arg replica "$r" '. == {commit:$commit,run:$run,attempt:$attempt,reference:$ref,replica:$replica}' "$d/identity.json"
  verify_manifest "$d" evidence.sha256 --quiet
  for file in identity.json build.exit SHA256SUMS declared-inputs.txt metadata-check.txt host-tools.txt; do
    manifest_covers "$d/evidence.sha256" "$file"
  done
  test "$(cat "$d/build.exit")" = 0
done
verify_payload "$a"
verify_payload "$b"
cmp "$a/source-identity.txt" "$b/source-identity.txt"
# Baseline keeps its exact host-environment gate. Controlled runs
# require identical declared inputs and untouched payloads; host
# variation is recorded separately as the variable under test.
scope=environment.txt
if [ "$PROFILE" != baseline ]; then
  scope=declared-inputs.txt
  for d in "$a" "$b"; do
    test -s "$d/metadata-check.txt"
    test -s "$d/declared-inputs.txt"
    test -s "$d/host-tools.txt"
  done
  cmp "$a/metadata-check.txt" "$b/metadata-check.txt"
fi
status=0
{
  echo "## $REFERENCE — official Xcode"
  echo '### Independent SHA-256 digests'
  echo '~~~'
  cat "$a/SHA256SUMS" "$b/SHA256SUMS"
  echo '~~~'
  echo "Profile: $PROFILE"
  if cmp -s "$a/$scope" "$b/$scope"; then
    echo "Required $scope: identical."
  else
    echo "Required $scope: DIFFERENT."
    diff -u "$a/$scope" "$b/$scope" || true
    status=1
  fi
  if cmp -s "$a/environment.txt" "$b/environment.txt"; then
    echo "Actual host/toolchain records match; cross-host-version independence is not established."
  else
    echo "Actual environment differs:"
    diff -u "$a/environment.txt" "$b/environment.txt" || true
  fi
  if cmp -s "$a/payload.tar" "$b/payload.tar"; then
    echo 'Complete canonical unsigned application payload: BYTE-IDENTICAL.'
  else
    echo 'Complete canonical unsigned application payload: DIFFERENT.'
    status=1
  fi
  if [ "$REFERENCE" = padmint ]; then
    if cmp -s "$a/PadMint-ios-unsigned.ipa" "$b/PadMint-ios-unsigned.ipa"; then
      echo 'Original upstream unsigned IPA: BYTE-IDENTICAL.'
    else
      echo 'Original upstream unsigned IPA: DIFFERENT.'
      status=1
    fi
  fi
} | tee "$GITHUB_STEP_SUMMARY"
# The pipeline above runs in a subshell; independently enforce all gates.
if [ "$PROFILE" = people-objc-small ]; then
  test -s "$a/objc-link-commands.txt"
  test -s "$b/objc-link-commands.txt"
fi
cmp "$a/$scope" "$b/$scope"
if ! cmp "$a/payload.tar" "$b/payload.tar"; then
  diff -u "$a/payload-list.txt" "$b/payload-list.txt" || true
  exit 1
fi
if [ "$REFERENCE" = padmint ]; then
  cmp "$a/PadMint-ios-unsigned.ipa" "$b/PadMint-ios-unsigned.ipa"
fi
if [ "$REFERENCE" = day-showcase ]; then
  cmp "$a/Day-Showcase-ios-unsigned.ipa" "$b/Day-Showcase-ios-unsigned.ipa"
fi
if [ "$REFERENCE" = graphics-gd ]; then
  echo "::warning::Mixed-toolchain probe only; not a qualified official Apple reference."
  exit 1
fi
