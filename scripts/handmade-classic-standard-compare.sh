#!/usr/bin/env bash
# Shared strict standard classic diagnostic comparator; preserve raw payloads.
set -euo pipefail
a=evidence/classic-all-$TARGET-1; b=evidence/classic-all-$TARGET-2
same() { if [ ! -f "$1" ] || [ ! -f "$2" ]; then echo missing; elif cmp -s "$1" "$2"; then echo identical; else echo different; fi; }
printf 'sdk\tvariant\treplicas\tvs-native-modern\tvs-native-classic\tclassification\n' > report.tsv
if [ -f "$a/direct/report.tsv" ] && [ -f "$b/direct/report.tsv" ]; then
  tail -n +2 "$a/direct/report.tsv" | while IFS=$'\t' read -r sdk variant status; do
    p="$a/direct/$sdk/$variant"; q="$b/direct/$sdk/$variant"
    pair=$(same "$p/payload.tar" "$q/payload.tar"); modern=not-comparable; classic=not-comparable; classification=unavailable
    if [ "$pair" = identical ]; then
      classification=$(jq -er .classification "$p/provenance.json")
      for d in "$p" "$q"; do (cd "$d" && sha256sum -c SHA256SUMS && sha256sum -c inputs.sha256); done
      if cmp -s "$p/inputs.sha256" "$q/inputs.sha256" && cmp -s "$p/provenance.json" "$q/provenance.json" && cmp -s "$p/sysroot.hash" "$q/sysroot.hash" && cmp -s "$a/source-inputs.json" "$b/source-inputs.json" && cmp -s "$a/profile.json" "$b/profile.json" && cmp -s "$a/linker-version.txt" "$b/linker-version.txt" && cmp -s "$a/linker.sha256" "$b/linker.sha256" && cmp -s "$a/native-modern.tar" "$b/native-modern.tar" && cmp -s "$a/native-classic.tar" "$b/native-classic.tar"; then
        modern=$(same "$p/payload.tar" "$a/native-modern.tar"); classic=$(same "$p/payload.tar" "$a/native-classic.tar")
      else pair=inputs-differ; fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$sdk" "$variant" "$pair" "$modern" "$classic" "$classification" >> report.tsv
  done
else echo "source build or probe incomplete" >> report.tsv; cat report.tsv; exit 1; fi
cat report.tsv | tee -a "$GITHUB_STEP_SUMMARY"
echo "Distinct SDKs with classic matches (candidate objects only):" | tee -a "$GITHUB_STEP_SUMMARY"
awk -F '\t' '$5=="identical" && $6=="candidate-object" {print $1}' report.tsv | sort -u | tee -a "$GITHUB_STEP_SUMMARY"
