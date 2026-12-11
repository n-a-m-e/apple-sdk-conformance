#!/usr/bin/env bash
set -euo pipefail
source scripts/evidence-common.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export GITHUB_REPOSITORY=fixture/repo GITHUB_RUN_ID=123 GITHUB_SHA=0123456789012345678901234567890123456789 GITHUB_RUN_ATTEMPT=1
export FIXTURE_ROOT="$root"
pin=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
printf '#!%s\n' "$(command -v bash)" > "$root/gh"
cat >> "$root/gh" <<'GH'
set -euo pipefail
test "$1" = api
run=${2##*/}
printf '%s\n' "$run" >> "$FIXTURE_ROOT/calls"
test "$run" = 7 || test "$run" = 8
jq -n --arg run "$run" --arg status "$(cat "$FIXTURE_ROOT/status")" '{id:($run|tonumber),head_repository:{full_name:"fixture/repo"},head_branch:"main",head_sha:"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",status:$status,path:".github/workflows/source.yml",conclusion:null,run_attempt:1}'
GH
chmod +x "$root/gh"
export PATH="$root:$PATH"
echo completed > "$root/status"
jq -n --arg pin "$pin" '[{run:"7",commit:$pin},{run:"7",commit:$pin},{run:"8",commit:$pin}]' > "$root/requests.json"
bash scripts/resolve-source-manifest.sh "$root/requests.json" > "$root/manifest.json"
test "$(wc -l < "$root/calls")" = 2
export SOURCE_MANIFEST=$(cat "$root/manifest.json")
jq -e '.requestCount==3 and .uniqueRunCount==2' <<< "$SOURCE_MANIFEST"
verify_pinned_run 7 "$pin"
verify_pinned_run 8 "$pin"
reject() { if "$@"; then echo "unexpected success: $*" >&2; exit 1; fi; }
reject verify_pinned_run 9 "$pin"
reject verify_pinned_run 7 bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
GITHUB_RUN_ID=456 reject verify_pinned_run 7 "$pin"
GITHUB_SHA=other reject verify_pinned_run 7 "$pin"
GITHUB_REPOSITORY=other/repo reject verify_pinned_run 7 "$pin"
SOURCE_MANIFEST='' reject verify_pinned_run 7 "$pin"
SOURCE_MANIFEST=$(jq -c '.sources += [.sources[0]]' <<< "$SOURCE_MANIFEST") reject verify_pinned_run 7 "$pin"
SOURCE_MANIFEST=$(jq -c '.sources[0].status="in_progress"' <<< "$SOURCE_MANIFEST") reject verify_pinned_run 7 "$pin"
test "$(wc -l < "$root/calls")" = 2
unset SOURCE_MANIFEST
echo in_progress > "$root/status"
reject bash scripts/resolve-source-manifest.sh "$root/requests.json"
jq -n '[{run:"7",commit:"",allowInProgress:true,workflowPath:".github/workflows/source.yml"}]' > "$root/snapshot.json"
export SOURCE_MANIFEST=$(bash scripts/resolve-source-manifest.sh "$root/snapshot.json")
verify_source_run 7 "$pin" true
reject verify_pinned_run 7 "$pin"
unset SOURCE_MANIFEST
jq -n '[{run:"7",commit:"",allowInProgress:true,workflowPath:".github/workflows/other.yml"}]' > "$root/wrong-path.json"
reject bash scripts/resolve-source-manifest.sh "$root/wrong-path.json"
echo completed > "$root/status"
jq -n --arg pin "$pin" '[{run:"7",commit:$pin},{run:"7",commit:"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]' > "$root/conflict.json"
reject bash scripts/resolve-source-manifest.sh "$root/conflict.json"
# Invalid policies fail before making network requests.
calls=$(wc -l < "$root/calls")
jq -n --arg pin "$pin" '[{run:"7",commit:$pin,allowInProgress:"true"}]' > "$root/invalid.json"
reject bash scripts/resolve-source-manifest.sh "$root/invalid.json"
jq -n '[{run:"7",commit:""}]' > "$root/invalid.json"
reject bash scripts/resolve-source-manifest.sh "$root/invalid.json"
test "$(wc -l < "$root/calls")" = "$calls"
echo 'Central source manifest tests passed (synthetic API, no network)'
