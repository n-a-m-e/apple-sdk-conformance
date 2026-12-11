#!/usr/bin/env bash
# Report-only preservation. Never archive SDK contents, executables or payloads.
set -euo pipefail
source scripts/evidence-common.sh
mkdir -p archive/reports
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cp ci/durable-report-sources.json archive/sources.json
jq 'map({run,commit,mode:"name",selector:.artifact})' archive/sources.json > "$scratch/requests.json"
export FROZEN_SOURCE_CATALOG=ci/frozen-historical-artifacts.json
export SOURCE_MANIFEST=$(bash scripts/resolve-source-manifest.sh "$scratch/requests.json")
jq -e '[.artifacts[] | {id,run,name,digest,size_in_bytes}] | sort_by(.run,.name)' <<< "$SOURCE_MANIFEST" > archive/artifact-identities.json
while IFS= read -r row; do
  id=$(jq -er .id <<< "$row")
  run=$(jq -er .run <<< "$row")
  commit=$(jq -er .commit <<< "$row")
  artifact=$(jq -er .artifact <<< "$row")
  file=$(jq -er .file <<< "$row")
  [[ "$id" =~ ^[a-z0-9-]+$ ]]
  test "$file" = report.tsv
  download_pinned_artifact "$run" "$commit" name "$artifact" "$scratch/$id"
  test -s "$scratch/$id/$file"
  test "$(head -n 1 "$scratch/$id/$file")" = "$(jq -er .header <<< "$row")"
  # Retain the original report bytes and explicitly no other downloaded files.
  mkdir -p "archive/reports/$id"
  cp "$scratch/$id/$file" "archive/reports/$id/$file"
done < <(jq -c '.[]' archive/sources.json)
(cd archive && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
(cd archive && sha256sum --strict -c SHA256SUMS)
tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -C archive -cf historical-reports.tar .
sha256sum historical-reports.tar > historical-reports.tar.sha256
echo "Preserved $(jq length archive/sources.json) exact original comparison reports with source ZIP identities; not a substitute for raw build artifacts or qualification." >> "$GITHUB_STEP_SUMMARY"
