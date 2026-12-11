#!/usr/bin/env bash
# Isolate the O0 branch inversion rule without disabling stack protection.
set -euo pipefail
source scripts/handmade-toolchain-common.sh
mkdir -p report/branch-rule
bash scripts/resolve-minidarwin-sdk.sh "$arch" report/branch-rule/release.json
root=$(jq -er .original report/branch-rule/release.json.sdk.json)
for side in modern-native modern-linux-23; do
  for r in 1 2; do
    (cd "inputs/$side-$r" && sha256sum -c object.sha256)
    test "$sourcehash" = "$(cat "inputs/$side-$r/source-hash.txt")"
  done
  cmp "inputs/$side-1/main.o" "inputs/$side-2/main.o"
done
printf 'llvm\tmode\tcompile\tnative-object\tllvm23-object\tstack-protection\tsha256\n' > report/branch-rule/results.tsv
for v in 22 23; do
  cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_$v.clang-unwrapped")/bin/clang"
  llvm="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_$v.llvm")"
  "$cc" --version > "report/branch-rule/llvm$v-version.txt"
  "$cc" -target "$TARGET" -x c -c /dev/null -o /dev/null -mllvm --help-hidden > "report/branch-rule/llvm$v-options.txt" 2>&1 || true
  grep -i 'o0prelegalizer.*disable-rule' "report/branch-rule/llvm$v-options.txt" || true
  option=$(sed -nE 's/^[[:space:]]+--([^ =]+o0prelegalizer[^ =]*-disable-rule)=.*/\1/p' "report/branch-rule/llvm$v-options.txt" | head -n1)
  rule_id=
  if [ "$v" = 22 ] && [ -n "$option" ]; then
    # Named identifiers are compiled out of release builds. Generate the
    # actual rule map from the same Nix-pinned LLVM source and TableGen.
    src=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.llvm.src")
    dev=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.llvm.dev")
    tblgen=
    for candidate in "$llvm/bin/llvm-tblgen" "$dev/bin/llvm-tblgen"; do
      if [ -x "$candidate" ]; then tblgen=$candidate; break; fi
    done
    test -n "$tblgen" || { echo "Pinned llvm-tblgen is unavailable"; exit 1; }
    inc="$src/llvm"
    if [ ! -f "$inc/lib/Target/AArch64/AArch64.td" ]; then inc="$src"; fi
    test -f "$inc/lib/Target/AArch64/AArch64.td"
    "$tblgen" -I "$inc/include" -I "$inc/lib/Target/AArch64" -gen-global-isel-combiner -combiners=AArch64O0PreLegalizerCombiner "$inc/lib/Target/AArch64/AArch64.td" -o report/branch-rule/llvm22-combiner.inc
    rule_id=$(python3 - <<'PY'
import re
from pathlib import Path
s=Path("report/branch-rule/llvm22-combiner.inc").read_text()
ids=set(re.findall(r"Combiner Rule #(\d+): opt_brcond_by_inverting_cond\b",s))
assert len(ids)==1,ids
print(ids.pop())
PY
)
    printf '%s\n' "$rule_id" > report/branch-rule/llvm22-inversion-rule-id.txt
    echo "Generated LLVM22 inversion rule ID: $rule_id"
  fi
  for mode in default disable-inversion; do
    dir="report/branch-rule/llvm$v-$mode"; mkdir -p "$dir"
    extra=()
    if [ "$mode" = disable-inversion ]; then
      if [ "$v" = 23 ]; then
        # The installed release version 23.1.5 omits the rule from the O0 group.
        printf '%s\t%s\tabsent-from-release-rule-group\t-\t-\t-\t-\n' "$v" "$mode" >> report/branch-rule/results.tsv
        continue
      fi
      if [ -z "$option" ] || [ -z "$rule_id" ]; then
        printf '%s\t%s\tunsupported-option\t-\t-\t-\t-\n' "$v" "$mode" >> report/branch-rule/results.tsv
        continue
      fi
      extra=(-mllvm "-$option=$rule_id")
    fi
    printf '%s\n' "${flags[@]}" "${metadata[@]}" "${extra[@]}" > "$dir/flags.txt"
    if ! "$cc" -target "$TARGET" -isysroot "$root" "${flags[@]}" "${metadata[@]}" "${extra[@]}" -c "$app/main.c" -o "$dir/main.o" > "$dir/compile.log" 2>&1; then
      printf '%s\t%s\tfailed\t-\t-\t-\t-\n' "$v" "$mode" >> report/branch-rule/results.tsv
      head -n 12 "$dir/compile.log"
      tail -n 8 "$dir/compile.log"
      continue
    fi
    "$llvm/bin/llvm-nm" -u "$dir/main.o" > "$dir/imports.txt"
    "$llvm/bin/llvm-objdump" --macho --disassemble "$dir/main.o" > "$dir/disassembly.txt"
    guard=missing
    if grep -q '___stack_chk_guard' "$dir/imports.txt" && grep -q '___stack_chk_fail' "$dir/imports.txt"; then guard=present; fi
    printf '%s\t%s\tpassed\t%s\t%s\t%s\t%s\n' "$v" "$mode" "$(same "$dir/main.o" inputs/modern-native-1/main.o)" "$(same "$dir/main.o" inputs/modern-linux-23-1/main.o)" "$guard" "$(sha256sum "$dir/main.o" | cut -d' ' -f1)" >> report/branch-rule/results.tsv
  done
done
cmp report/branch-rule/llvm22-default/main.o inputs/modern-native-1/main.o
cmp report/branch-rule/llvm23-default/main.o inputs/modern-linux-23-1/main.o
test "$(awk -F '\t' '$3=="passed" && $6!="present"{n++} END{print n+0}' report/branch-rule/results.tsv)" = 0
cat report/branch-rule/results.tsv
# The numeric control must actually run; failures are not successful qualification.
test -s report/branch-rule/llvm22-disable-inversion/main.o
