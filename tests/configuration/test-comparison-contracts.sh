#!/usr/bin/env bash
set -euo pipefail
source scripts/evidence-common.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
a="$root/a"; b="$root/b"
mkdir -p "$a" "$b"
reject() { if "$@"; then echo "unexpected success: $*" >&2; exit 1; fi; }
printf 'source\n' > "$a/source-hash.txt"
cp "$a/source-hash.txt" "$b/source-hash.txt"
reject same_contract application-source "$a" "$b"
echo '{}' > "$a/reference.json"
cp "$a/reference.json" "$b/reference.json"
same_contract application-source "$a" "$b"
reject same_contract unknown "$a" "$b"
reject same_contract apple-canonical-route "$a" "$b" '../bad'
same_contract minimal-sdk-lane "$a" "$b"
echo '{}' > "$a/candidate.json"
reject same_contract minimal-sdk-lane "$a" "$b"
cp "$a/candidate.json" "$b/candidate.json"
same_contract minimal-sdk-lane "$a" "$b"
mkdir -p "$a/handmade-c" "$b/handmade-c"
for f in profile.json sdk.txt toolchain.txt; do echo identical > "$a/$f"; cp "$a/$f" "$b/$f"; done
cp "$a/source-hash.txt" "$a/handmade-c/source-hash.txt"
cp "$b/source-hash.txt" "$b/handmade-c/source-hash.txt"
same_contract minimal-isolation-replica "$a" "$b" handmade-c
reject same_contract minimal-isolation-replica "$a" "$b"
echo 'Named provenance contract checks passed (synthetic)'
