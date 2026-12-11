#!/usr/bin/env bash
set -euo pipefail
source scripts/evidence-common.sh
printf 'sdk\ttarget\tstage\treplicas\tvs-apple\tclassification\n' > report.tsv
while IFS=$'\t' read -r sdk target; do
  a="evidence/linker-recovery-$sdk--$target-1"; b="evidence/linker-recovery-$sdk--$target-2"
  for stage in retargeted-replay metadata-only binder-spelling-corrected binder-supplemented; do
    if [ "$sdk" = pli-darwin ] && [ "$stage" = binder-spelling-corrected ]; then continue; fi
    if [ "$sdk" = zero-csharp-darwin ] && [ "$stage" = binder-supplemented ]; then continue; fi
    pair=$(same "$a/$stage/payload.tar" "$b/$stage/payload.tar"); match=not-comparable
    if [ "$pair" = identical ]; then
      for d in "$a" "$b"; do verify_payload "$d/$stage"; verify_manifest "$d" inputs.sha256; done
      if same_contract hash-recovery-relink "$a" "$b"; then
        match=$(same "$a/$stage/payload.tar" "$a/apple-payload.tar")
      else pair=inputs-differ; fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\tshared-object-linker-control\n' "$sdk" "$target" "$stage" "$pair" "$match" >> report.tsv
  done
done < <(jq -r '.include[] | select(.replica==1) | [.sdk,.target] | @tsv' <<< "$MATRIX")
{ echo 'Shared reference objects only, not independent SDK compilation. Binder supplementation is a diagnostic, not an unmodified SDK result.'; echo '~~~'; cat report.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
