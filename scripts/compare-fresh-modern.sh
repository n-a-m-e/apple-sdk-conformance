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
if ! cmp -s "$n1/default/payload.tar" "$l1/default/payload.tar"; then
  echo "Strict native payload equality NOT achieved; no SDK rollout." | tee -a "$GITHUB_STEP_SUMMARY"
  cmp -l "$n1/default/handmade-ios.app/handmade-ios" "$l1/default/handmade-ios.app/handmade-ios" | head -n 80 || true
  diff -u "$n1/default/macho.txt" "$l1/default/macho.txt" || true
  exit 1
fi
echo "Strict native payload equality achieved for this retargeted and metadata-aligned MiniDarwin route only." | tee -a "$GITHUB_STEP_SUMMARY"
