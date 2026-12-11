#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
printf 'sdk\ttarget\tmode\treplica1\treplica2\tobjects\toriginal-link\tretargeted-link\town-retargeted-link\town-original-link\n' > report.tsv
readstatus() { if [ -f "$1" ]; then cat "$1"; else printf unavailable; fi; }

while IFS=$'\t' read -r sdk target mode; do
  a="evidence/research-$sdk--$target-1"; b="evidence/research-$sdk--$target-2"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$sdk" "$target" "$mode" "$(readstatus "$a/result.txt")" "$(readstatus "$b/result.txt")" "$(same "$a/main.o" "$b/main.o" unavailable)" "$(same "$a/stubs/payload.tar" "$b/stubs/payload.tar" unavailable)" "$(same "$a/retargeted/payload.tar" "$b/retargeted/payload.tar" unavailable)" "$(same "$a/own-retargeted/payload.tar" "$b/own-retargeted/payload.tar" unavailable)" "$(same "$a/own-stubs/payload.tar" "$b/own-stubs/payload.tar" unavailable)" >> report.tsv
done < <(jq -r '.include[] | select(.replica==1) | [.sdk,.target,.mode] | @tsv' <<< "$MATRIX")
{ echo 'Research-only component evidence; shared object and framework inventory are not independent SDK qualification.'; echo '~~~'; cat report.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
