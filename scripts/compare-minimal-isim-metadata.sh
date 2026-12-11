#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
same_contract isim-metadata evidence/isim-metadata-1 evidence/isim-metadata-2
cat evidence/isim-metadata-1/result.txt | tee -a "$GITHUB_STEP_SUMMARY"
for reference in generated apple; do
  for replica in 1 2; do verify_payload "evidence/isim-metadata-$replica/$reference-version"; done
  cmp "evidence/isim-metadata-1/$reference-version/payload.tar" "evidence/isim-metadata-2/$reference-version/payload.tar"
done
cat evidence/isim-metadata-1/version-controls.tsv | tee -a "$GITHUB_STEP_SUMMARY"
echo 'Diagnostic metadata alignment, not unmodified SDK qualification.' >> "$GITHUB_STEP_SUMMARY"
