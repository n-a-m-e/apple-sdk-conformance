#!/usr/bin/env bash
# Verify the common preparation handoff without changing SDK inputs.
set -euo pipefail
family=$1
contract=$(nix eval --json --file ci/sdk-adapters.nix "$family.preparation")
sourceDir=$(jq -er .sourceDirectory <<< "$contract")
sourceMode=$(jq -er .sourceMode <<< "$contract")
rootPolicy=$(jq -er .rootPolicy <<< "$contract")
if [ "$family" != research ]; then sourceDir="${!sourceDir}"; fi
test -d "$sourceDir"
test -d "$EVIDENCE"
test "$(cat "$EVIDENCE/target.txt")" = "$TARGET"
case "$rootPolicy" in
  required) test -n "${SYSROOT:-}" && test -d "$SYSROOT";;
  optional) if [ -n "${SYSROOT:-}" ]; then test -d "$SYSROOT"; fi;;
  none) ;;
  *) exit 1;;
esac
mkdir -p "$EVIDENCE/preparation"
while read -r file; do
  test -f "$EVIDENCE/$file"
  (cd "$EVIDENCE" && sha256sum "$file")
done < <(jq -r '.evidenceFiles[]' <<< "$contract") > "$EVIDENCE/preparation/inputs.sha256"
if [ "$family" = minimal ]; then jq -e '.order|type=="array" and length>0' "$PLAN" >/dev/null; fi
jq -n --arg family "$family" --arg sdk "$SDK" --arg target "$TARGET" --arg sourceMode "$sourceMode" --arg rootPolicy "$rootPolicy" --arg rootPresent "${SYSROOT:+true}" '{schemaVersion:1,family:$family,sdk:$sdk,target:$target,sourceMode:$sourceMode,rootPolicy:$rootPolicy,rootPresent:($rootPresent=="true"),qualification:false}' > "$EVIDENCE/preparation/contract.json"
