#!/usr/bin/env bash
# Run upstream Makefiles unchanged, with explicit public compiler and linker tools.
set -euo pipefail
out="$PWD/evidence"
cc="$(dependency_package llvm22-clang)/bin/clang"
package=$(dependency_package cctools)
ld=$(find -L "$package/bin" -maxdepth 1 -type f -name '*-ld' -print -quit)
test -x "$ld"
llvm=$(dependency_package lit-llvm-22)
sha256sum "$cc" "$ld" "$llvm/bin/llvm-nm" > "$out/tools.sha256"
work="$CASE_TMP"
stage=inventory
mkdir -p "$work/unit-tests/test-cases" "$work/bin"
cp -R "$src/unit-tests/"{bin,include} "$work/unit-tests/"
mapfile -t names < <(jq -er '.tests[]' evidence/case.json)
cp -R "${names[@]/#/$src/unit-tests/test-cases/}" "$work/unit-tests/test-cases/"
chmod -R u+w "$work"
ln -s "$llvm/bin/llvm-nm" "$work/bin/nm"
# The selected tests need no Apple SDK. Clang's own resource headers supply stddef.h.
resource=$("$cc" -print-resource-dir)
triple=$(jq -er .target evidence/case.json)
export PATH="$work/bin:$PATH"
cd "$work/unit-tests/test-cases"
stage=test
# Invoke Apple's own recursive runner, not the Xcode-dependent top-level driver.
LD_UNIT_TEST_CONCURRENCY=2 timeout 360 perl ../bin/make-recursive.pl all ARCH=x86_64 \
  "BUILT_PRODUCTS_DIR=$work/bin" "CC=$cc -target $triple -nostdinc -isystem $resource/include" \
  "LD=$ld" "OSX_SDK=" "IOS_SDK=" "SDK=" > "$out/make-recursive.txt"
