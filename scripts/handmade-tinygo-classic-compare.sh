#!/usr/bin/env bash
# Existing strict TinyGo comparison, extracted without changing its classification.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
a="evidence/${TINYGO_PREFIX:-tinygo-classic}-$TARGET-1"; b="evidence/${TINYGO_PREFIX:-tinygo-classic}-$TARGET-2"
for f in native-classic.tar source-inputs.json linker-version.txt profile.json tinygo/provenance.json tinygo/source-hash.txt tinygo/compiler.txt tinygo/stub-linker.txt; do cmp "$a/$f" "$b/$f"; done
printf 'assembly\tstub-linker\tobject\tvariant\treplicas\tvs-classic\tsha256\n' > report.tsv
tail -n +2 "$a/tinygo/report.tsv" | while IFS=$'\t' read -r asm tool object variant state; do
  x="$a/tinygo/$asm/$tool/$object/$variant"; y="$b/tinygo/$asm/$tool/$object/$variant"
  pair=missing; match=not-comparable; hash=-
  if [ -f "$x/payload.tar" ] && [ -f "$y/payload.tar" ]; then
    for d in "$x" "$y"; do verify_payload "$d"; verify_manifest "$d" inputs.sha256; done
    pair=inputs-differ
    if cmp -s "$x/inputs.sha256" "$y/inputs.sha256"; then
      pair=different
      if cmp -s "$x/payload.tar" "$y/payload.tar"; then
        pair=identical; match=different
        if cmp -s "$x/payload.tar" "$a/native-classic.tar"; then match=identical; fi
        hash=$(sha256sum "$x/payload.tar" | cut -d' ' -f1)
      fi
    fi
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$asm" "$tool" "$object" "$variant" "$pair" "$match" "$hash" >> report.tsv
done
cat report.tsv | tee -a "$GITHUB_STEP_SUMMARY"
