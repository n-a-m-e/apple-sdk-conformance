#!/usr/bin/env bash
# Preserve the original report schema and family-specific qualification contract.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
mkdir report
printf 'app\tlinux-pair\tapple-sdk-pair\tobject\tcomplete-bundle\n' > report/isolation.tsv
l=evidence/minimal-open-linux-1; m=evidence/minimal-open-linux-2
a=evidence/minimal-apple-sdk-open-mac-1; b=evidence/minimal-apple-sdk-open-mac-2
for app in handmade-c bazel-minimal handmade-uikit; do
  lp=missing; ap=missing; obj=not-comparable; bundle=not-comparable
  if verified_build "$l/$app" && verified_build "$m/$app" && same_files "$l" "$m" "sdk.txt" "toolchain.txt" "profile.json" "$app/source-hash.txt"; then
    lp=different
    if cmp -s "$l/$app/payload.tar" "$m/$app/payload.tar"; then lp=identical; fi
  fi
  if verified_build "$a/$app" && verified_build "$b/$app" && same_files "$a" "$b" "sdk.txt" "toolchain.txt" "profile.json" "$app/source-hash.txt"; then
    ap=different
    if cmp -s "$a/$app/payload.tar" "$b/$app/payload.tar"; then ap=identical; fi
  fi
  if [ "$lp" = identical ] && [ "$ap" = identical ] && same_files "$l" "$a" "profile.json" "toolchain.txt" "$app/reference.json" "$app/source-hash.txt"; then
    obj=different; bundle=different
    if cmp -s "$l/$app/main.o" "$a/$app/main.o"; then obj=identical; fi
    if cmp -s "$l/$app/payload.tar" "$a/$app/payload.tar"; then bundle=identical; fi
    diff -u "$l/$app/object-headers.txt" "$a/$app/object-headers.txt" > "report/$app-object.diff" || true
    diff -u "$l/$app/macho.txt" "$a/$app/macho.txt" > "report/$app-executable.diff" || true
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$app" "$lp" "$ap" "$obj" "$bundle" >> report/isolation.tsv
done
{ echo 'Apple SDK vs iSim, pinned open LLVM; no default Xcode equivalence implied.'; echo '~~~'; cat report/isolation.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
