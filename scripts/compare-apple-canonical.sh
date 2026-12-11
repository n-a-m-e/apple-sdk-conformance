#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
printf 'target\ttoolchain\treplicas\tcanonical-sha256\n' > report.tsv
status=0
while read -r target; do
  a="evidence/apple-reference-$target-1"; b="evidence/apple-reference-$target-2"
  for route in open-llvm native-xcode; do
    state=missing-or-failed; hash=-
    if [ -f "$a/$route/payload.tar" ] && [ -f "$b/$route/payload.tar" ]; then
      verify_payload "$a/$route"
      verify_payload "$b/$route"
      state=inputs-differ
      if same_files "$a" "$b" "profile.json" "reference.json" "source-hash.txt" "sdk.txt" "xcode.txt" "nixpkgs.txt" "$route/compiler.txt"; then
        state=different
        if cmp -s "$a/$route/payload.tar" "$b/$route/payload.tar"; then state=identical; hash=$(sha256sum "$a/$route/payload.tar" | cut -d' ' -f1); fi
      fi
    fi
    printf '%s\t%s\t%s\t%s\n' "$target" "$route" "$state" "$hash" >> report.tsv
    if [ "$state" != identical ]; then status=1; fi
  done
done < <(jq -r '.include[] | select(.replica==1) | .target' <<< "$MATRIX")
{ echo 'Official Apple SDK reference: open LLVM and native Xcode are distinct toolchain routes.'; echo '~~~'; cat report.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
exit "$status"
