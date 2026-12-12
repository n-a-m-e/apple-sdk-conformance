#!/usr/bin/env bash
# Delegate discovery, scheduling, simulator lifecycle and assertions to upstream.
set -euo pipefail
test "$(uname -s)" = Darwin
root="$PWD"
mkdir -p runtime-evidence
out="$root/runtime-evidence"
jq -e --arg id "$LINKER_ID" '.profiles | index($id) != null' tests/mold-macho.json >/dev/null
jq -e --arg mode "$MODE" '.modes | index($mode) != null' tests/mold-macho.json >/dev/null
jq -n --arg commit "$GITHUB_SHA" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" --arg linker "$LINKER_ID" --arg mode "$MODE" --arg replica "$REPLICA" '{commit:$commit,run:$run,attempt:$attempt,linker:$linker,mode:$mode,replica:$replica}' > "$out/identity.json"
nix eval --impure --json --expr '(import ./ci/registry.nix {}).linkers.'"$LINKER_ID" > "$out/linker.json"
jq '.git.mold' ci/source-lock.json > "$out/source-pin.json"
patched=$(nix build --impure --no-link --print-out-paths --expr 'import ./ci/mold-test-source.nix { id = builtins.getEnv "LINKER_ID"; }')
nix hash path "$patched" > "$out/source-nar.txt"
cp tests/mold-macho.json "$out/suite.json"
work=$(mktemp -d "$RUNNER_TEMP/mold-test.XXXXXX")
cp -R "$patched/." "$work/"
chmod -R u+w "$work"
cd "$work"
export CARGO_TARGET_DIR="$work/target" CARGO_HOME="$work/cargo-home"
xcodebuild -version > "$out/xcode.txt"
xcrun --show-sdk-version > "$out/macos-sdk.txt"
rustc --version > "$out/rustc.txt"
cargo --version > "$out/cargo.txt"
sha256sum Cargo.lock | awk '{print $1}' > "$out/cargo-lock.sha256"
mode_args=()
case "$MODE" in
  native) mode_args=(--native);;
  host) mode_args=(--host);;
  ios-arm64-simulator) mode_args=(--triple arm64-apple-ios-simulator);;
esac
patterns=()
while IFS= read -r pattern; do patterns+=("$pattern"); done < <(jq -er '.patterns[]' "$out/suite.json")
timeout=$(jq -er .timeoutSeconds "$out/suite.json")
args=(--locked --release -p mold-macho-cli --test integration -- "${patterns[@]}" "${mode_args[@]}" --timeout "$timeout")
cargo test "${args[@]}" --list > "$out/inventory.txt" 2>&1
count=$(sed -n 's/^total: tests=\([0-9][0-9]*\)$/\1/p' "$out/inventory.txt")
test -n "$count" && test "$count" -gt 0
rc=0
cargo test "${args[@]}" > "$out/harness.log" 2>&1 || rc=$?
printf '%s\n' "$rc" > "$out/harness.exit"
test -x "$CARGO_TARGET_DIR/release/mold"
sha256sum "$CARGO_TARGET_DIR/release/mold" | awk '{print $1}' > "$out/linker.sha256"
results="$CARGO_TARGET_DIR/release/mold-test/out/test/results"
# Keep only upstream logs/status records, never SDKs or generated binaries.
test -d "$results"
mkdir -p "$out/results"
cp -R "$results/." "$out/results/"
python3 "$root/scripts/mold-runtime-report.py" "$out" "$count"
exit "$rc"
