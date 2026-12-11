#!/usr/bin/env bash
set -e
source scripts/evidence-common.sh
mkdir report
status=0
for tool in apple apple27 viraptor applecross; do
  a="evidence/resources-$tool-1"
  b="evidence/resources-$tool-2"
  if verify_manifest "$a" SHA256SUMS && verify_manifest "$b" SHA256SUMS && manifest_covers "$a/SHA256SUMS" resources.tar && manifest_covers "$b/SHA256SUMS" resources.tar && same_files "$a" "$b" fixture-source.json && cmp -s "$a/resources.tar" "$b/resources.tar" && grep -q "/Assets.car$" "$a/output-files.txt" && grep -q "/Assets.car$" "$b/output-files.txt"; then
    echo "$tool: independent resource outputs match" | tee -a "$GITHUB_STEP_SUMMARY"
  else
    echo "$tool: missing or different independent outputs" | tee -a "$GITHUB_STEP_SUMMARY"
    status=1
  fi
  reference=apple
  if [ "$tool" = applecross ]; then reference=apple27; fi
  if [ "$tool" != apple ] && [ "$tool" != apple27 ] && ! cmp -s "evidence/resources-$reference-1/resources.tar" "$a/resources.tar"; then
    echo "$tool: not byte-identical to $reference" | tee -a "$GITHUB_STEP_SUMMARY"
    status=1
    if [ -f evidence/resources-apple-1/resources.tar ] && [ -f "$a/resources.tar" ]; then
      nix shell "$NIXPKGS#diffoscopeMinimal" -c diffoscope --timeout 120 --text "report/$tool.txt" "evidence/resources-$reference-1/resources.tar" "$a/resources.tar" || true
    fi
  fi
done
test "$status" = 0
