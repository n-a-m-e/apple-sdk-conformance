#!/usr/bin/env bash
# Test existing LLVM23 options; never change upstream app or disable stack protection.
set -euo pipefail
source scripts/handmade-toolchain-common.sh
mkdir -p report/codegen
for r in 1 2; do
  (cd "inputs/modern-native-$r" && sha256sum -c object.sha256)
  (cd "inputs/modern-linux-23-$r" && sha256sum -c object.sha256)
  test "$sourcehash" = "$(cat "inputs/modern-native-$r/source-hash.txt")"
done
cmp inputs/modern-native-1/main.o inputs/modern-native-2/main.o
cmp inputs/modern-linux-23-1/main.o inputs/modern-linux-23-2/main.o
bash scripts/resolve-minidarwin-sdk.sh "$arch" report/codegen/release.json
root=$(jq -er .original report/codegen/release.json.sdk.json)
cc=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_23.clang-unwrapped")/bin/clang
llvm=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_23.llvm")
"$cc" --version > report/codegen/compiler.txt
printf 'option\tcompile\tnative-object\tstack-check-imports\tsha256\n' > report/codegen/results.tsv
for variant in default no-fast-isel no-selectiondag-sp no-branch-fold no-block-placement no-tail-merge no-global-isel no-aarch64-global-isel; do
  extra=()
  case "$variant" in
    no-fast-isel) extra=(-mllvm -fast-isel=false);;
    no-selectiondag-sp) extra=(-mllvm -enable-selectiondag-sp=false);;
    no-branch-fold) extra=(-mllvm -disable-branch-fold);;
    no-block-placement) extra=(-mllvm -disable-block-placement);;
    no-tail-merge) extra=(-mllvm -enable-tail-merge=false);;
    no-global-isel) extra=(-mllvm -global-isel=false);;
    no-aarch64-global-isel) extra=(-mllvm -aarch64-enable-global-isel-at-O=-1);;
  esac
  dir=report/codegen/$variant; mkdir -p "$dir"
  printf '%s\n' "${flags[@]}" "${metadata[@]}" "${extra[@]}" > "$dir/flags.txt"
  if ! "$cc" -target "$TARGET" -isysroot "$root" "${flags[@]}" "${metadata[@]}" "${extra[@]}" -c "$app/main.c" -o "$dir/main.o" > "$dir/compile.log" 2>&1; then
    printf '%s\tfailed\t-\t-\t-\n' "$variant" >> report/codegen/results.tsv
    cat "$dir/compile.log"
    continue
  fi
  "$llvm/bin/llvm-nm" -u "$dir/main.o" > "$dir/imports.txt"
  "$llvm/bin/llvm-objdump" --macho --disassemble "$dir/main.o" > "$dir/disassembly.txt"
  protection=missing
  if grep -q '___stack_chk_fail' "$dir/imports.txt" && grep -q '___stack_chk_guard' "$dir/imports.txt"; then protection=present; fi
  result=different
  if cmp -s "$dir/main.o" inputs/modern-native-1/main.o; then result=identical; fi
  printf '%s\tpassed\t%s\t%s\t%s\n' "$variant" "$result" "$protection" "$(sha256sum "$dir/main.o" | cut -d' ' -f1)" >> report/codegen/results.tsv
done
cmp report/codegen/default/main.o inputs/modern-linux-23-1/main.o
test "$(awk -F '\t' '$1=="default"{print $4}' report/codegen/results.tsv)" = present
cat report/codegen/results.tsv
# Trace machine branch selection across the same original source and headers.
# Pass dumps are diagnostics, not transformed object inputs.
if [ "${TRACE_CODEGEN:-0}" = 1 ]; then
  mkdir -p report/codegen/trace
  for version in 22 23; do
    compiler=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_${version}.clang-unwrapped")/bin/clang
    "$compiler" -target "$TARGET" -isysroot "$root" "${flags[@]}" "${metadata[@]}" -mllvm -print-after-all -mllvm -filter-print-funcs=main -c "$app/main.c" -o "report/codegen/trace/llvm$version.o" > "report/codegen/trace/llvm$version.stdout" 2> "report/codegen/trace/llvm$version.passes"
    grep -E '^# Machine code for function main|^# \*\*\* IR Dump After|^\*\*\* IR Dump After|[[:space:]]Bcc[[:space:]]|[[:space:]]B %bb\.|BL .*stack_chk_fail' "report/codegen/trace/llvm$version.passes" > "report/codegen/trace/llvm$version.branches" || true
    test -s "report/codegen/trace/llvm$version.branches"
  done
  cmp report/codegen/trace/llvm22.o inputs/modern-native-1/main.o
  cmp report/codegen/trace/llvm23.o inputs/modern-linux-23-1/main.o
  diff -u report/codegen/trace/llvm22.branches report/codegen/trace/llvm23.branches > report/codegen/trace/branch-pass.diff || test "$?" = 1
  # Record a bounded excerpt in logs; complete original pass dumps are artifacts.
  head -n 120 report/codegen/trace/branch-pass.diff
fi
