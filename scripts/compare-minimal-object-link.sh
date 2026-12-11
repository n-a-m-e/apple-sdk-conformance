#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
a=evidence/object-link-diagnostic-1
b=evidence/object-link-diagnostic-2
same_contract object-link-reference "$a" "$b"
mkdir report
printf 'app\tprofile\tgraphics-replicas\tomarchy-replicas\tcross-object-origin-bundle\n' > report/diagnostic.tsv
status=0
for app in handmade-c bazel-minimal; do
  if [ "$app" = handmade-c ]; then profiles=(main aligned unoptimized-strong unoptimized-all); else profiles=(main aligned); fi
  for profile in "${profiles[@]}"; do
    p="$a/$app/$profile/graphics-gd"; q="$b/$app/$profile/graphics-gd"
    r="$a/$app/$profile/omarchy"; s="$b/$app/$profile/omarchy"
    for d in "$p" "$q" "$r" "$s"; do verify_payload "$d"; done
    g=different; o=different; cross=different
    if cmp -s "$p/payload.tar" "$q/payload.tar"; then g=identical; fi
    if cmp -s "$r/payload.tar" "$s/payload.tar"; then o=identical; fi
    if [ "$g" = identical ] && [ "$o" = identical ] && cmp -s "$p/payload.tar" "$r/payload.tar"; then cross=identical; fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$app" "$profile" "$g" "$o" "$cross" >> report/diagnostic.tsv
    if [ "$g" != identical ] || [ "$o" != identical ]; then status=1; fi
    if [[ "$profile" == unoptimized-* || ( "$app" == bazel-minimal && "$profile" == aligned ) ]] && [ "$cross" != identical ]; then status=1; fi
  done
done
{ echo 'Shared Graphics-GD link SDK: diagnostic only, not independent SDK application qualification.'; echo '~~~'; cat report/diagnostic.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
echo "$status" > report/diagnostic.exit
