#!/usr/bin/env bash
# Keep test observations separate from workflow outcomes and payload qualification.
set -euo pipefail
out=$1
mkdir -p "$out"
nix eval --json --file ci/upstream-test-history.nix > "$out/sources.json"
printf 'run\tcommit\tconfiguration\tupstream-release\ttest\tresult\n' > "$out/tests.tsv"
printf 'run\tstatus\n' > "$out/coverage.tsv"
while IFS=$'\t' read -r run commit; do
  if ! gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" | jq -e --arg repo "$GITHUB_REPOSITORY" --arg sha "$commit" '.head_repository.full_name==$repo and .head_branch=="main" and .head_sha==$sha and .status=="completed"' >/dev/null; then
    printf '%s\tunverified-run\n' "$run" >> "$out/coverage.tsv"
    continue
  fi
  if ! gh run download "$run" --pattern 'upstream-macho-*' --dir "$out/$run"; then
    printf '%s\tmissing-artifacts\n' "$run" >> "$out/coverage.tsv"
    continue
  fi
  for dir in "$out/$run"/upstream-macho-*; do
    test -d "$dir" || continue
    if [ ! -s "$dir/results.json" ] || [ ! -s "$dir/source.json" ]; then
      printf '%s\tmissing-report:%s\n' "$run" "$(basename "$dir")" >> "$out/coverage.tsv"
      continue
    fi
    release=$(jq -er .release "$dir/source.json")
    jq -er --arg run "$run" --arg commit "$commit" --arg config "$(basename "$dir")" --arg release "$release" '.cases|to_entries[]|[$run,$commit,$config,$release,.key,.value.result]|@tsv' "$dir/results.json" >> "$out/tests.tsv"
  done
  printf '%s\tretrieved\n' "$run" >> "$out/coverage.tsv"
done < <(jq -r '.[]|[.run,.commit]|@tsv' "$out/sources.json")
