#!/usr/bin/env bash
# Run upstream Makefiles unchanged, with explicit public compiler and linker tools.
set -euo pipefail
source scripts/dependencies.sh
mkdir -p ld64-evidence
out="$PWD/ld64-evidence"
jq -n --arg commit "$GITHUB_SHA" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" --arg replica "$REPLICA" '{commit:$commit,run:$run,attempt:$attempt,replica:($replica|tonumber)}' > "$out/identity.json"
cp tests/ld64-regressions.json "$out/suite.json"
jq '.git.ld64' ci/source-lock.json > "$out/source-pin.json"
src=$(nix flake prefetch --json "$(nix eval --raw --expr '(import ./ci/sources.nix).uri "ld64"')" | jq -er .storePath)
nix hash path "$src" > "$out/source-nar.txt"
cc="$(dependency_build clang --impure --expr 'import ./ci/compiler-package.nix { id = "llvm22-clang"; }')/bin/clang"
package=$(dependency_build classic --impure --expr 'import ./ci/linker-package.nix { id = "cctools"; }')
ld=$(find -L "$package/bin" -maxdepth 1 -type f -name '*-ld' -print -quit)
test -x "$ld"
pin=$(pinned_nixpkgs)
llvm=$(dependency_build inspect "$pin#llvmPackages_22.llvm")
sha256sum "$cc" "$ld" "$llvm/bin/llvm-nm" | awk '{print $1}' > "$out/tools.sha256"
work=$(mktemp -d "$RUNNER_TEMP/ld64-tests.XXXXXX")
cp -R "$src/unit-tests" "$work/unit-tests"
chmod -R u+w "$work"
mkdir -p "$work/bin"
ln -s "$llvm/bin/llvm-nm" "$work/bin/nm"
# The selected tests need no Apple SDK. Clang's own resource headers supply stddef.h.
resource=$("$cc" -print-resource-dir)
triple=$(jq -er .target "$out/suite.json")
export PATH="$work/bin:$PATH"
rc=0
while IFS= read -r name; do
  [[ "$name" =~ ^[A-Za-z0-9_-]+$ ]]
  d="$work/unit-tests/test-cases/$name"
  test -f "$d/Makefile"
  status=0
  UNIT_TEST_NAME="$name" timeout 120 make -C "$d" all ARCH=x86_64 \
    "BUILT_PRODUCTS_DIR=$work/bin" "CC=$cc -target $triple -nostdinc -isystem $resource/include" \
    "LD=$ld" "OSX_SDK=" "IOS_SDK=" "SDK=" > "$out/$name.log" 2>&1 || status=$?
  # Missing PASS, explicit FAIL, timeout and nonzero make exit all fail.
  if [ "$status" = 0 ] && grep -Fx "PASS $name" "$out/$name.log" && ! grep -Eq '^FAIL([[:space:]]|$)' "$out/$name.log"; then
    echo PASS > "$out/$name.status"
  else
    echo FAIL > "$out/$name.status"
    rc=1
  fi
done < <(jq -er '.tests[]' "$out/suite.json")
printf '%s\n' "$rc" > "$out/exit"
(cd "$out" && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
exit "$rc"
