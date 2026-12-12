#!/usr/bin/env bash
set -euo pipefail
source scripts/dependencies.sh
mkdir -p reduction-evidence
out="$PWD/reduction-evidence"
repo="$PWD"
policy=tests/reduction.json
jq -e --arg p "$REDUCE_PROPERTY" '.properties | index($p) != null' "$policy" >/dev/null
cp "$policy" "$out/policy.json"
jq -n --arg commit "$GITHUB_SHA" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" --arg property "$REDUCE_PROPERTY" '{commit:$commit,run:$run,attempt:$attempt,property:$property}' > "$out/identity.json"
export SDK_ID=$(jq -er .sdk "$policy") SDK_TARGET=$(jq -er .target "$policy") COMPILER_ID=$(jq -er .compiler "$policy")
test "$SDK_TARGET" = simulator
expr='import ./ci/sdk.nix { sdk = builtins.getEnv "SDK_ID"; target = builtins.getEnv "SDK_TARGET"; }'
compiled=$(dependency_build compiled --impure --expr "($expr).compiled")
linked=$(dependency_build linked --impure --expr "($expr).linked")
cc="$(dependency_build cc --impure --expr 'import ./ci/compiler-package.nix { id = builtins.getEnv "COMPILER_ID"; }')/bin/clang"
for side in control candidate; do
  export LINKER_ID=$(jq -er --arg side "$side" '.[$side]' "$policy")
  registry_json linkers "$LINKER_ID" > "$out/$side.json"
  ld="$(dependency_build "$side" --impure --expr 'import ./ci/linker-package.nix { id = builtins.getEnv "LINKER_ID"; }')/bin/ld64.lld"
  jq -n --arg path "$ld" --slurpfile definition "$out/$side.json" '{path:$path,definition:$definition[0]}' > "$out/$side-tool.json"
done
pin=$(pinned_nixpkgs)
objdump="$(dependency_build inspect "$pin#llvmPackages_22.llvm")/bin/llvm-objdump"
nix eval --json --file minimal-build-profiles.nix handmade > "$out/profile.json"
registry_json apps "$(jq -er .fixture "$policy")" > "$out/app.json"
src=$(nix flake prefetch --json "$(jq -er .source "$out/app.json")" | jq -er .storePath)
nix hash path "$compiled" > "$out/compiled.nar"
nix hash path "$linked" > "$out/linked.nar"
sha256sum "$cc" "$objdump" "$(jq -er .path "$out/control-tool.json")" "$(jq -er .path "$out/candidate-tool.json")" > "$out/tools.sha256"
export REDUCTION_CONFIG="$out/config.json" REDUCTION_SCRIPT="$repo/scripts/reduction-interesting.py"
jq -n --arg compilerPath "$cc" --arg compiled "$compiled" --arg linked "$linked" --arg objdump "$objdump" --arg property "$REDUCE_PROPERTY" --slurpfile profile "$out/profile.json" --slurpfile control "$out/control-tool.json" --slurpfile candidate "$out/candidate-tool.json" '{compilerPath:$compilerPath,compiled:$compiled,linked:$linked,objdump:$objdump,property:$property,profile:$profile[0],control:$control[0],candidate:$candidate[0]}' > "$REDUCTION_CONFIG"
seconds=$(jq -er .timeoutSeconds "$policy")
work=$(mktemp -d "$RUNNER_TEMP/reduce.XXXXXX")
cd "$work"
cp "$src/$(jq -er .file "$out/app.json")" fixture.c
chmod u+w fixture.c
cp fixture.c "$out/original.c"
printf '%s\n' '#!/usr/bin/env bash' 'exec python3 "$REDUCTION_SCRIPT"' > interesting
chmod +x interesting
status=0
./interesting > "$out/initial.log" 2>&1 || status=$?
case "$status" in
  0) ;;
  1) echo no-discrepancy > "$out/status"; exit 0;;
  *) echo initial-measurement-failed > "$out/status"; exit 1;;
esac
for side in control candidate; do cp "work/$side.txt" "$out/initial-$side.txt"; done
before=$(wc -c < fixture.c)
status=0
timeout "$seconds" creduce --n 2 --timeout 60 "$work/interesting" fixture.c > "$out/creduce.log" 2>&1 || status=$?
printf '%s\n' "$status" > "$out/reducer.exit"
./interesting > "$out/final.log" 2>&1
cp fixture.c "$out/reduced.c"
for side in control candidate; do cp "work/$side.txt" "$out/final-$side.txt"; done
after=$(wc -c < fixture.c)
printf 'original=%s\nreduced=%s\n' "$before" "$after" > "$out/sizes.txt"
if [ "$after" -lt "$before" ]; then echo reduced > "$out/status"; else echo unchanged > "$out/status"; fi
