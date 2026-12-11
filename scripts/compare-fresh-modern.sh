#!/usr/bin/env bash
# Shared original strict gate. No metadata normalization or modified output.
set -euo pipefail
n1=builds/modern-native-1; n2=builds/modern-native-2
l1="builds/modern-linux-$LLVM_VERSION-1"; l2="builds/modern-linux-$LLVM_VERSION-2"
mkdir -p report
for d in "$n1" "$n2" "$l1" "$l2"; do
  (cd "$d" && sha256sum -c object.sha256 && cd default && sha256sum -c SHA256SUMS)
  cmp "$n1/profile.json" "$d/profile.json"
  cmp "$n1/source-hash.txt" "$d/source-hash.txt"
done
for d in "$l1" "$l2"; do (cd "$d" && sha256sum -c inputs.sha256); done
# Older fixed MiniDarwin runs predate explicit candidate names; new named
# SDK lanes must prove both worker identities match the requested candidate.
candidate=${CANDIDATE_SDK:-minidarwin}
for d in "$l1" "$l2"; do
  if [ -f "$d/candidate-sdk.txt" ]; then
    test "$(cat "$d/candidate-sdk.txt")" = "$candidate"
  else
    test "$candidate" = minidarwin
  fi
done
echo "Candidate SDK: $candidate" | tee -a "$GITHUB_STEP_SUMMARY"
for f in main.o xcode.txt sdk-build.txt compiler.txt linker.txt default/payload.tar; do cmp "$n1/$f" "$n2/$f"; done
for f in main.o inputs.sha256 release.json compiler.txt linker.txt linker.sha256 shared-linker-store-path.txt experimental-switches.txt llvm-version.txt default/payload.tar; do cmp "$l1/$f" "$l2/$f"; done
for pair in "$n1:$l1" "$n2:$l2"; do
  n=${pair%%:*}; l=${pair#*:}
  test "$(sha256sum "$n/default/payload.tar" | cut -d' ' -f1)" = "$(cat "$l/reference.sha256")"
  test "$(cat "$l/llvm-version.txt")" = "$LLVM_VERSION"
done
echo "Native pair and fresh LLVM $LLVM_VERSION pair each reproduce." | tee -a "$GITHUB_STEP_SUMMARY"
sha256sum "$n1/default/payload.tar" "$l1/default/payload.tar" | tee -a "$GITHUB_STEP_SUMMARY"
if cmp -s "$n1/main.o" "$l1/main.o"; then echo "Fresh objects identical"; else echo "Fresh objects differ"; fi
# Keep exact original load commands and byte differences as diagnostic evidence.
for side in native linux; do
  d="$n1"; if [ "$side" = linux ]; then d="$l1"; fi
  cp "$d/default/macho.txt" "report/$side-macho.txt"
  cp "$d/linker.txt" "report/$side-linker.txt"
  grep -A 12 LC_BUILD_VERSION "$d/default/macho.txt" > "report/$side-build-version.txt"
done
diff -u report/native-build-version.txt report/linux-build-version.txt > report/build-version.diff || test "$?" = 1
cmp -l "$n1/default/handmade-ios.app/handmade-ios" "$l1/default/handmade-ios.app/handmade-ios" > report/byte-differences.txt || test "$?" = 1
sha256sum "$n1/default/payload.tar" "$l1/default/payload.tar" > report/payloads.sha256
# Optional simulator probes compare original outputs and never alter the default gate.
if [ "${SIMULATOR_LAYOUT_PROBES:-0}" = 1 ]; then
  printf 'variant\tnative-bytes\tcandidate-bytes\toverlap-differences\tentry-offset\tstrict-payload\n' > report/simulator-layout.tsv
  for variant in default pad40 pad50 pad60; do
    for d in "$l1" "$l2"; do (cd "$d/$variant" && sha256sum -c SHA256SUMS); done
    cmp "$l1/$variant/payload.tar" "$l2/$variant/payload.tar"
    n="$n1/default/handmade-ios.app/handmade-ios"
    c="$l1/$variant/handmade-ios.app/handmade-ios"
    cmp -l "$n" "$c" > "report/$variant-byte-differences.txt" || test "$?" = 1
    diff -u "$n1/default/macho.txt" "$l1/$variant/macho.txt" > "report/$variant-macho.diff" || test "$?" = 1
    equal=different
    if cmp -s "$n1/default/payload.tar" "$l1/$variant/payload.tar"; then equal=identical; fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$variant" "$(wc -c < "$n")" "$(wc -c < "$c")" "$(wc -l < "report/$variant-byte-differences.txt")" "$(awk '/entryoff /{print $2;exit}' "$l1/$variant/macho.txt")" "$equal" >> report/simulator-layout.tsv
  done
  cat report/simulator-layout.tsv | tee -a "$GITHUB_STEP_SUMMARY"
fi
if ! cmp -s "$n1/default/payload.tar" "$l1/default/payload.tar"; then
  echo "Strict native payload equality NOT achieved; no SDK rollout." | tee -a "$GITHUB_STEP_SUMMARY"
  cmp -l "$n1/default/handmade-ios.app/handmade-ios" "$l1/default/handmade-ios.app/handmade-ios" | head -n 80 || true
  diff -u "$n1/default/macho.txt" "$l1/default/macho.txt" || true
  exit 1
fi
echo "Strict native payload equality achieved for this explicitly prepared and metadata-aligned $candidate route only." | tee -a "$GITHUB_STEP_SUMMARY"
