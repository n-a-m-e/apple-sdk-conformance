#!/usr/bin/env bash
# One unchanged upstream UUID fixture plus an explicitly labelled real-import control.
# Never remove SDK exports, modify objects after assembly, or rewrite executables.
set -euo pipefail
source scripts/modern-layout-environment.sh
layout=${SHARED_LLVM_PATH:?}/bin/ld64.lld
binder=${BINDER_LLVM_PATH:?}/bin/ld64.lld
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
llvm=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.llvm")
mkdir -p evidence controls
(cd fixture && sha256sum -c SHA256SUMS)
for r in 1 2; do
  (cd "native-$r" && sha256sum -c SHA256SUMS)
  cmp "native-$r/inputs.sha256" fixture/SHA256SUMS
done
cmp native-1/a native-2/a
cmp native-1/d native-2/d
cp fixture/SHA256SUMS evidence/fixture.sha256
# ___nan is already declared by the unchanged pinned upstream libSystem stub.
# The control is never executed; it tests preservation of an actual relocation.
grep -F '___nan' fixture/sdk/usr/lib/libSystem.tbd
cat > controls/import.s <<'ASM'
.globl _main
_main:
  callq ___nan
  retq
ASM
"$llvm/bin/llvm-mc" -filetype=obj -triple=x86_64-apple-darwin controls/import.s -o controls/import.o
"$llvm/bin/llvm-nm" -u controls/import.o | tee evidence/control-imports.txt
grep -Eq '(^|[[:space:]])___nan$' evidence/control-imports.txt
sha256sum controls/import.s controls/import.o > evidence/control-inputs.sha256
common=(-arch x86_64 -platform_version macos 13.0 13.0 -syslibroot "$PWD/fixture/sdk" -lSystem -e _main -no_adhoc_codesign)
printf 'linker\tcontrol\tbytes\tundefined-binder\treal-import\tsha256\n' > evidence/controls.tsv
for tool in layout binder; do
  exe=$layout; if [ "$tool" = binder ]; then exe=$binder; fi
  "$exe" --version > "evidence/$tool-version.txt"
  sha256sum "$exe" | cut -d' ' -f1 > "evidence/$tool-linker.sha256"
  for mode in original no-uuid chained-import lazy-import; do
    dir="evidence/$tool/$mode"; mkdir -p "$dir"
    case "$mode" in
      original) "$exe" "${common[@]}" -final_output products/a fixture/test.o -o "$dir/a";;
      no-uuid) "$exe" "${common[@]}" -no_uuid fixture/test.o -o "$dir/a";;
      chained-import) "$exe" "${common[@]}" -fixup_chains controls/import.o -o "$dir/a";;
      lazy-import) "$exe" "${common[@]}" -no_fixup_chains controls/import.o -o "$dir/a";;
    esac
    "$llvm/bin/llvm-nm" -u "$dir/a" > "$dir/imports.txt"
    "$llvm/bin/llvm-objdump" --macho --private-headers "$dir/a" > "$dir/headers.txt"
    present=no; actual=no
    if grep -Eq '(^|[[:space:]])dyld_stub_binder$' "$dir/imports.txt"; then present=yes; fi
    if grep -Eq '(^|[[:space:]])___nan$' "$dir/imports.txt"; then actual=yes; fi
    if [[ "$mode" = *-import ]]; then test "$actual" = yes; fi
    if [ "$mode" = lazy-import ]; then
      test "$present" = yes
      grep -q LC_DYLD_INFO "$dir/headers.txt"
    fi
    if [ "$tool" = binder ] && [ "$mode" != lazy-import ]; then test "$present" = no; fi
    if [ "$tool" = layout ] && [ "$mode" = original ]; then test "$present" = yes; fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$tool" "$mode" "$(stat -c %s "$dir/a")" "$present" "$actual" "$(sha256sum "$dir/a" | cut -d' ' -f1)" >> evidence/controls.tsv
    if [ "$mode" = original ] || [ "$mode" = no-uuid ]; then
      native=native-1/a; if [ "$mode" = no-uuid ]; then native=native-1/d; fi
      rc=0
      cmp -l "$native" "$dir/a" > "$dir/byte-differences.txt" 2> "$dir/cmp.log" || rc=$?
      test "$rc" -le 1
      printf '%s %s native-bytes=%s candidate-bytes=%s differing-overlap=%s\n' "$tool" "$mode" "$(stat -c %s "$native")" "$(stat -c %s "$dir/a")" "$(wc -l < "$dir/byte-differences.txt")" | tee -a evidence/differences.txt
    fi
  done
done
cat evidence/controls.tsv
(cd evidence && find layout binder -name a -type f | LC_ALL=C sort | xargs sha256sum > SHA256SUMS)
