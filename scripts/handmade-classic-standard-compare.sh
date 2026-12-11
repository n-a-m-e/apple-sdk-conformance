#!/usr/bin/env bash
# Shared strict standard classic diagnostic comparator; preserve raw payloads.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
a=evidence/classic-all-$TARGET-1; b=evidence/classic-all-$TARGET-2
printf 'sdk\tvariant\treplicas\tvs-native-modern\tvs-native-classic\tclassification\n' > report.tsv
if [ -f "$a/direct/report.tsv" ] && [ -f "$b/direct/report.tsv" ]; then
  tail -n +2 "$a/direct/report.tsv" | while IFS=$'\t' read -r sdk variant status; do
    p="$a/direct/$sdk/$variant"; q="$b/direct/$sdk/$variant"
    pair=$(same "$p/payload.tar" "$q/payload.tar"); modern=not-comparable; classic=not-comparable; classification=unavailable
    if [ "$pair" = identical ]; then
      classification=$(jq -er .classification "$p/provenance.json")
      for d in "$p" "$q"; do verify_payload "$d"; verify_manifest "$d" inputs.sha256; done
      if same_files "$p" "$q" "inputs.sha256" "provenance.json" "sysroot.hash" && same_files "$a" "$b" "source-inputs.json" "profile.json" "linker-version.txt" "linker.sha256" "native-modern.tar" "native-classic.tar"; then
        modern=$(same "$p/payload.tar" "$a/native-modern.tar"); classic=$(same "$p/payload.tar" "$a/native-classic.tar")
      else pair=inputs-differ; fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$sdk" "$variant" "$pair" "$modern" "$classic" "$classification" >> report.tsv
  done
else echo "source build or probe incomplete" >> report.tsv; cat report.tsv; exit 1; fi
cat report.tsv | tee -a "$GITHUB_STEP_SUMMARY"
echo "Distinct SDKs with classic matches (candidate objects only):" | tee -a "$GITHUB_STEP_SUMMARY"
awk -F '\t' '$5=="identical" && $6=="candidate-object" {print $1}' report.tsv | sort -u | tee -a "$GITHUB_STEP_SUMMARY"
