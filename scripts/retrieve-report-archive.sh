#!/usr/bin/env bash
# Retrieve a versioned report-only release by its independently recorded SHA-256.
# A caller supplies the trusted digest; never trust a downloaded checksum alone.
set -euo pipefail
digest=$1 dest=$2
[[ "$digest" =~ ^[a-f0-9]{64}$ ]]
test ! -e "$dest"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
gh release download "evidence-reports-$digest" --repo "$GITHUB_REPOSITORY" --pattern 'historical-reports.tar*' --dir "$scratch"
printf '%s  %s\n' "$digest" "$scratch/historical-reports.tar" | sha256sum --strict -c -
python3 "$(dirname "$0")/verify-report-archive.py" "$scratch/historical-reports.tar" "$dest"
