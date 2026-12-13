#!/usr/bin/env bash
# Run upstream Makefiles unchanged, with explicit public compiler and linker tools.
set -euo pipefail
source scripts/dependencies.sh
out="$PWD/evidence"
src=$(dependency_source "$(jq -er .source.sourceKey <<< "$CASE_JSON")" "$(jq -er .source.uri <<< "$CASE_JSON")" "$out/source.json")
tools=$(dependency_package classic-tools classic-test-tools)
export PATH="$tools/bin:$PATH"
cc="$(dependency_package clang llvm22-clang)/bin/clang"
package=$(dependency_package classic cctools)
ld=$(find -L "$package/bin" -maxdepth 1 -type f -name '*-ld' -print -quit)
test -x "$ld"
llvm=$(dependency_package inspect lit-llvm-22)
sha256sum "$cc" "$ld" "$llvm/bin/llvm-nm" | awk '{print $1}' > "$out/tools.sha256"
work=$(mktemp -d "$RUNNER_TEMP/ld64-tests.XXXXXX")
trap 'rm -rf "$work"' EXIT
cp -R "$src/unit-tests" "$work/unit-tests"
chmod -R u+w "$work"
mkdir -p "$work/bin"
ln -s "$llvm/bin/llvm-nm" "$work/bin/nm"
# The selected tests need no Apple SDK. Clang's own resource headers supply stddef.h.
resource=$("$cc" -print-resource-dir)
triple=$(jq -er .target <<< "$CASE_JSON")
export PATH="$work/bin:$PATH"
while IFS= read -r name; do
  [[ "$name" =~ ^[A-Za-z0-9_-]+$ ]]
  d="$work/unit-tests/test-cases/$name"
  test -f "$d/Makefile"
  status=0
  UNIT_TEST_NAME="$name" timeout 120 make -C "$d" all ARCH=x86_64 \
    "BUILT_PRODUCTS_DIR=$work/bin" "CC=$cc -target $triple -nostdinc -isystem $resource/include" \
    "LD=$ld" "OSX_SDK=" "IOS_SDK=" "SDK=" > "$out/$name.log" 2>&1 || status=$?
  # Retain native Makefile output; the independent verifier interprets it once.
  printf '%s\n' "$status" > "$out/$name.exit"
done < <(jq -er '.tests[]' <<< "$CASE_JSON")
