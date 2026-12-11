#!/usr/bin/env bash
set -euo pipefail
source scripts/evidence-common.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
a="$root/a"; b="$root/b"
mkdir -p "$a" "$b"
reject() { if "$@"; then echo "unexpected success: $*" >&2; exit 1; fi; }
printf 'original payload\n' > "$a/payload.tar"
echo 0 > "$a/build.exit"
echo profile > "$a/profile.json"
(cd "$a" && sha256sum payload.tar > SHA256SUMS)
cp -a "$a/." "$b/"
verified_build "$a"
test "$(same "$a/payload.tar" "$b/payload.tar")" = identical
test "$(same "$a/payload.tar" "$b/absent")" = missing
test "$(same "$a/payload.tar" "$b/absent" unavailable)" = unavailable
same_files "$a" "$b" profile.json
same_optional_files "$a" "$b" absent
reject same_files "$a" "$b" absent
echo other > "$b/profile.json"
reject same_files "$a" "$b" profile.json
reject same_optional_files "$a" "$b" profile.json
echo extra > "$b/optional"
reject same_optional_files "$a" "$b" optional
echo 1 > "$b/build.exit"
reject verified_build "$b"
echo 0 > "$b/build.exit"
echo tampered >> "$b/payload.tar"
reject verified_build "$b"
# A correct checksum of a different file must not verify an unchecked payload.
(cd "$b" && sha256sum profile.json > SHA256SUMS)
verify_manifest "$b" SHA256SUMS
reject verify_payload "$b"
(cd "$b" && sha256sum payload.tar > SHA256SUMS)
echo invalid-manifest-line >> "$b/SHA256SUMS"
reject verify_payload "$b"
: > "$b/SHA256SUMS"
reject verify_payload "$b"
export GITHUB_RUN_ID=123 GITHUB_SHA=deadbeef
jq -n '{schema:"test",run:"123",commit:"deadbeef",replica:"1"}' > "$a/evidence.json"
(cd "$a" && sha256sum evidence.json payload.tar > evidence.sha256)
verify_envelope "$a" test 1
reject verify_envelope "$a" test 2
reject verify_envelope "$a" other 1
GITHUB_RUN_ID=456 reject verify_envelope "$a" test 1
GITHUB_SHA=other reject verify_envelope "$a" test 1
(cd "$a" && sha256sum payload.tar > evidence.sha256)
reject verify_envelope "$a" test 1
echo "Synthetic verification checks passed (not qualification)"
