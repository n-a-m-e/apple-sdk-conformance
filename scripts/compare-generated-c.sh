#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
mkdir report
a=evidence/generated-c-x86_64-apple-ios17.0-simulator-1; b=evidence/generated-c-x86_64-apple-ios17.0-simulator-2
x=apple/minimal-apple-sdk-open-mac-1/handmade-c; y=apple/minimal-apple-sdk-open-mac-2/handmade-c
state=missing-or-failed
if [ -f "$a/apple-aligned/payload.tar" ] && [ -f "$b/apple-aligned/payload.tar" ]; then
  for d in "$a/apple-aligned" "$b/apple-aligned" "$x" "$y"; do verify_payload "$d"; done
  state=inputs-differ
  if same_files "$a" "$b" "apple-aligned/stub.sha256" "repaired-sdk-hash.txt" "reference-source.json" "tools.txt" "handmade-profile.json" && cmp -s "$x/source-hash.txt" "$y/source-hash.txt" && [ "$(cat "$x/source-hash.txt")" = "$(jq -er .hash "$a/reference-source.json")" ] && cmp -s "$x/payload.tar" "$y/payload.tar"; then
    state=different
    if cmp -s "$a/apple-aligned/payload.tar" "$b/apple-aligned/payload.tar" && cmp -s "$a/apple-aligned/payload.tar" "$x/payload.tar"; then state=identical; fi
  fi
fi
printf "Apple-aligned generated simulator payload: %s\n" "$state" | tee report/apple-aligned.txt | tee -a "$GITHUB_STEP_SUMMARY"
a=evidence/generated-c-arm64-apple-ios17.0-1; b=evidence/generated-c-arm64-apple-ios17.0-2
x=apple-device/apple-reference-arm64-apple-ios17.0-1/open-llvm; y=apple-device/apple-reference-arm64-apple-ios17.0-2/open-llvm
state=missing-or-failed
if [ -f "$a/apple-aligned/payload.tar" ] && [ -f "$b/apple-aligned/payload.tar" ]; then
  for d in "$a/apple-aligned" "$b/apple-aligned" "$x" "$y"; do verify_payload "$d"; done
  state=inputs-differ
  if same_files "$a" "$b" "apple-aligned/stub.sha256" "repaired-sdk-hash.txt" "reference-source.json" "tools.txt" "handmade-profile.json" && cmp -s "$x/../source-hash.txt" "$y/../source-hash.txt" && [ "$(cat "$x/../source-hash.txt")" = "$(jq -er .hash "$a/reference-source.json")" ] && cmp -s "$x/../profile.json" "$a/handmade-profile.json" && cmp -s "$x/payload.tar" "$y/payload.tar"; then
    state=different
    if cmp -s "$a/apple-aligned/payload.tar" "$b/apple-aligned/payload.tar" && cmp -s "$a/apple-aligned/payload.tar" "$x/payload.tar"; then state=identical; fi
  fi
fi
printf "Apple-aligned generated device payload: %s\n" "$state" | tee -a report/apple-aligned.txt "$GITHUB_STEP_SUMMARY"
printf 'target\tgenerated-objects\tgenerated-bundles\tvs-isim-unoptimized\n' > report/comparison.tsv
for target in arm64-apple-ios17.0 x86_64-apple-ios17.0-simulator; do
  a="evidence/generated-c-$target-1"; b="evidence/generated-c-$target-2"
  obj=missing; bundle=missing; cross=not-comparable
  if [ -s "$a/main.o" ] && [ -s "$b/main.o" ]; then
    obj=different
    if cmp -s "$a/main.o" "$b/main.o"; then obj=identical; fi
  fi
  if [ -s "$a/payload.tar" ] && [ -s "$b/payload.tar" ]; then
    verify_payload "$a"
    verify_payload "$b"
    bundle=inputs-differ
    if same_files "$a" "$b" "oss-source-archives.sha256" "repaired-sdk-hash.txt" "tools.txt" "reference-source.json"; then
      bundle=different
      if cmp -s "$a/payload.tar" "$b/payload.tar"; then bundle=identical; fi
    fi
    if [[ "$target" == *simulator ]] && [ "$bundle" = identical ]; then
      x=baseline/minimal-open-linux-1/handmade-c
      y=baseline/minimal-open-linux-2/handmade-c
      verify_payload "$x"
      verify_payload "$y"
      if cmp -s "$x/payload.tar" "$y/payload.tar" && cmp -s <(jq -S . "$x/reference.json") <(jq -S . "$a/reference.json") && [ "$(cat "$x/source-hash.txt")" = "$(jq -er .hash "$a/reference-source.json")" ]; then
        cross=different
        if cmp -s "$a/payload.tar" "$x/payload.tar"; then cross=identical; fi
        diff -u "$x/object-headers.txt" "$a/object-headers.txt" > report/object-headers.diff || true
        diff -u <(tail -n +2 "$x/object-disassembly.txt") <(tail -n +2 "$a/object-disassembly.txt") > report/object-disassembly.diff || true
        diff -u "$x/macho.txt" "$a/macho.txt" > report/executable-headers.diff || true
      fi
    fi
  fi
  printf '%s\t%s\t%s\t%s\n' "$target" "$obj" "$bundle" "$cross" >> report/comparison.tsv
done
{ echo 'Generated libc-only SDK, public XNU header repair: exploratory provenance, not full SDK qualification.'; echo '~~~'; cat report/comparison.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
