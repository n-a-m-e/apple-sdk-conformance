#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
printf 'sdk\ttarget\tstage\treplicas\tvs-generated\tvs-apple-sdk-open-llvm\n' > report.tsv
while IFS=$'\t' read -r sdk target; do
  a="evidence/retarget-$sdk--$target-1"; b="evidence/retarget-$sdk--$target-2"
  x="reference/generated-c-$target-1"; y="reference/generated-c-$target-2"
  verify_payload "$x"
  verify_payload "$y"
  cmp "$x/payload.tar" "$y/payload.tar"
  if [[ "$target" == *simulator ]]; then
    aa=apple/minimal-apple-sdk-open-mac-1/handmade-c
    ab=apple/minimal-apple-sdk-open-mac-2/handmade-c
    verify_payload "$aa"
    verify_payload "$ab"
    cmp "$aa/payload.tar" "$ab/payload.tar"
    cmp "$aa/source-hash.txt" "$ab/source-hash.txt"
    test "$(cat "$aa/source-hash.txt")" = "$(jq -er .hash "$x/reference-source.json")"
  else
    aa=apple-device/apple-reference-$target-1/open-llvm
    ab=apple-device/apple-reference-$target-2/open-llvm
    verify_payload "$aa"
    verify_payload "$ab"
    cmp "$aa/payload.tar" "$ab/payload.tar"
    cmp "$aa/../source-hash.txt" "$ab/../source-hash.txt"
    cmp "$aa/../profile.json" "$ab/../profile.json"
    test "$(cat "$aa/../source-hash.txt")" = "$(jq -er .hash "$x/reference-source.json")"
  fi
  mapfile -t stages < <(jq -r --arg sdk "$sdk" '(.common + (.extra[$sdk] // []))[]' ci/retarget-stages.json)
  test "${#stages[@]}" -ge 5
  for stage in "${stages[@]}"; do
    file="$stage/payload.tar"; ref=payload.tar
    if [ "$stage" = object ]; then file=main.o; ref=main.o; fi
    pair=$(same "$a/$file" "$b/$file")
    cross=not-comparable
    apple_cross=not-comparable
    if [ "$pair" = identical ]; then
      for d in "$a" "$b"; do if [ "$stage" != object ]; then verify_payload "$d/$stage"; fi; done
      if same_files "$a" "$b" "application.json" "source.json" "original-sdk-hash.txt" "tools.txt" "handmade-profile.json"; then
        case "$stage" in
          retargeted) input=retargeted-input-hash.txt;;
          aligned|apple-aligned) input="$stage-input-hash.txt";;
          order-*|binder-force) input=apple-aligned-input-hash.txt;;
          runtime-binder-declared|corrected-executable-export) input="$stage/input-hash.txt";;
          *) input=original-sdk-hash.txt;;
        esac
        if cmp -s "$a/$input" "$b/$input"; then
           cross=$(same "$a/$file" "$x/$ref")
           apple_cross=$(same "$a/$file" "$aa/$ref")
         else pair=inputs-differ; fi
      else pair=inputs-differ; fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$sdk" "$target" "$stage" "$pair" "$cross" "$apple_cross" >> report.tsv
  done
done < <(jq -r '.include[] | select(.replica==1) | [.sdk,.target] | @tsv' <<< "$MATRIX")
{ echo 'Experimental macOS-origin SDK retargeting; not native iOS SDK qualification or runtime compatibility.'; echo '~~~'; cat report.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
