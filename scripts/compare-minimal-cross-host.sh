#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
mkdir report
summary=report/summary.md
printf 'Compiler profile: %s\n\n' "$(cat evidence/minimal-open-linux-1/profile.txt)" > "$summary"
echo '| Reference | Open Linux pair | Open Mac pair | Apple Mac pair | Open Linux vs Mac | Open vs Apple |' >> "$summary"
echo '|---|---|---|---|---|---|' >> "$summary"
pair() {
  local left="evidence/minimal-$1-1" right="evidence/minimal-$1-2" app="$2"
  if verified_build "$left/$app" && verified_build "$right/$app"; then
    if same_files "$left" "$right" "$app/reference.json" "$app/source-hash.txt" "profile.json" "sdk.txt" "toolchain.txt" "$app/payload.tar"; then echo identical; else echo different; fi
  else echo missing-or-failed; fi
}
status=0
while IFS= read -r app; do
  linux=$(pair open-linux "$app")
  mac=$(pair open-mac "$app")
  apple=$(pair apple-mac "$app")
  open=not-comparable
  cross=not-comparable
  l="evidence/minimal-open-linux-1"; m="evidence/minimal-open-mac-1"; a="evidence/minimal-apple-mac-1"
  if [ "$linux" = identical ] && [ "$mac" = identical ]; then
    if same_files "$l" "$m" "profile.json" "sdk.txt" "toolchain.txt" "$app/source-hash.txt"; then
      if cmp -s "$l/$app/payload.tar" "$m/$app/payload.tar"; then open=identical; else open=different; fi
    else open=inputs-differ; fi
  fi
  if [ "$open" = identical ] && [ "$apple" = identical ] && same_files "$l" "$a" "profile.json" "$app/source-hash.txt"; then
    if cmp -s "$l/$app/payload.tar" "$a/$app/payload.tar"; then cross=identical; else cross=different; fi
  fi
  echo "| $app | $linux | $mac | $apple | $open | $cross |" >> "$summary"
  for lane in open-linux open-mac apple-mac; do
    for replica in 1 2; do
      p="evidence/minimal-$lane-$replica/$app"
      if verified_build "$p"; then
        printf '%s %s %s %s\n' "$app" "$lane" "$replica" "$(cat "$p/SHA256SUMS")" >> report/payload-hashes.txt
      fi
    done
  done
  if [ "$cross" != identical ]; then status=1; fi
done < <(jq -r '.order[]' evidence/minimal-plan/minimal-plan.json)
cat "$summary" >> "$GITHUB_STEP_SUMMARY"
cat "$summary"
echo "$status" > report/strict.exit
