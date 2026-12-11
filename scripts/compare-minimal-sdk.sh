#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
mkdir report
plan=evidence/minimal-linux-plan/plan.json
printf 'app\ttarget\tsdk\tstatus\tpayload1\tpayload2\n' > report/replicas.tsv
printf 'app\ttarget\tsdk1\tsdk2\tpayload\texecutable\n' > report/cross-sdk.tsv
while IFS=$'\t' read -r sdk target id scope; do
  a="evidence/linux-minimal-$id-1"; b="evidence/linux-minimal-$id-2"
  while IFS= read -r app; do
    x="$a/$app"; y="$b/$app"; p1=-; p2=-; state=missing-or-failed
    if verified_build "$x"; then p1=$(awk '{print $1}' "$x/SHA256SUMS"); fi
    if verified_build "$y"; then p2=$(awk '{print $1}' "$y/SHA256SUMS"); fi
    if [ "$p1" != - ] && [ "$p2" != - ]; then
      state=inputs-differ
      if same_optional_files "$a" "$b" candidate.json target.txt tools.txt compiler.txt sdk-hash.txt sdk-source.json release.txt zig-package.txt objc4-source.json && same_files "$x" "$y" "reference.json" "source-hash.txt"; then
        state=different
        if cmp -s "$x/payload.tar" "$y/payload.tar"; then state=identical; fi
      fi
    elif [ "$scope" = compile-only ] && [ -s "$x/object.sha256" ] && [ -s "$y/object.sha256" ]; then
      state=compile-only
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$app" "$target" "$sdk" "$state" "$p1" "$p2" >> report/replicas.tsv
  done < <(jq -r '.order[]' "$plan")
done < <(jq -r '.lanes[] | [.sdk,.target,.id,.scope] | @tsv' "$plan")
# Compare all unordered SDK pairs for each app and exact target.
while IFS=$'\t' read -r app target sdk1 sdk2 state1 state2; do
  payload=not-comparable; executable=not-comparable
  if [ "$state1" = identical ] && [ "$state2" = identical ]; then
    a="evidence/linux-minimal-$sdk1--$target-1/$app"
    b="evidence/linux-minimal-$sdk2--$target-1/$app"
    if same_files "$a" "$b" "reference.json" "source-hash.txt"; then
      payload=different; executable=different
      if cmp -s "$a/payload.tar" "$b/payload.tar"; then payload=identical; fi
      if cmp -s <(head -n 1 "$a/files.sha256") <(head -n 1 "$b/files.sha256"); then executable=identical; fi
    fi
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$app" "$target" "$sdk1" "$sdk2" "$payload" "$executable" >> report/cross-sdk.tsv
done < <(awk -F '\t' 'NR>1 {a[NR]=$0} END {for(i=2;i<=NR;i++) for(j=i+1;j<=NR;j++){split(a[i],x,"\t");split(a[j],y,"\t");if(x[1]==y[1] && x[2]==y[2] && x[3]!=y[3])print x[1]"\t"x[2]"\t"x[3]"\t"y[3]"\t"x[4]"\t"y[4]}}' report/replicas.tsv)
jq -r '.catalog | to_entries[] | select(.value.adapter==null) | [.key,.value.scope,.value.reason] | @tsv' "$plan" > report/not-scheduled.tsv
{ echo '### Independent replicas'; echo '~~~'; cat report/replicas.tsv; echo '~~~'; echo '### Cross-SDK same-target comparisons'; echo '~~~'; cat report/cross-sdk.tsv; echo '~~~'; echo '### Non-executable candidates'; echo '~~~'; cat report/not-scheduled.tsv; echo '~~~'; } >> "$GITHUB_STEP_SUMMARY"
cat report/replicas.tsv report/cross-sdk.tsv
# Report original and aligned object comparisons separately from bundle qualification.
printf 'app\tprofile\tgraphics-pair\tomarchy-pair\tcross-sdk\n' > report/object-controls.tsv
while IFS= read -r app; do
  profiles=(main.o aligned.o)
  if [ "$app" = handmade-c ]; then profiles+=(unoptimized-strong.o optimized-all.o unoptimized-all.o); fi
  for file in "${profiles[@]}"; do
    g1="evidence/linux-minimal-graphics-gd--arm64-apple-ios17.0-1/$app"
    g2="evidence/linux-minimal-graphics-gd--arm64-apple-ios17.0-2/$app"
    o1="evidence/linux-minimal-omarchy--arm64-apple-ios17.0-1/$app"
    o2="evidence/linux-minimal-omarchy--arm64-apple-ios17.0-2/$app"
    g=missing; o=missing; cross=not-comparable
    if [ -s "$g1/$file" ] && [ -s "$g2/$file" ]; then
      g=different; if cmp -s "$g1/$file" "$g2/$file"; then g=identical; fi
    fi
    if [ -s "$o1/$file" ] && [ -s "$o2/$file" ]; then
      o=different; if cmp -s "$o1/$file" "$o2/$file"; then o=identical; fi
    fi
    if [ "$g" = identical ] && [ "$o" = identical ] && cmp -s "$g1/source-hash.txt" "$o1/source-hash.txt"; then
      cross=different
      if cmp -s "$g1/$file" "$o1/$file"; then cross=identical; fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$app" "$file" "$g" "$o" "$cross" >> report/object-controls.tsv
  done
done < <(jq -r '.order[]' "$plan")
{ echo '### Object diagnostics (not complete app qualification)'; echo '~~~'; cat report/object-controls.tsv; echo '~~~'; } >> "$GITHUB_STEP_SUMMARY"
cat report/object-controls.tsv
