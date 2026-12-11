#!/usr/bin/env bash
# Replay immutable evidence, never build or qualify a fresh candidate.
set -euo pipefail
identity() {
  gh api "repos/$GITHUB_REPOSITORY/actions/runs/$1" | jq -e --arg repo "$GITHUB_REPOSITORY" --arg sha "$2" '.head_repository.full_name==$repo and .head_branch=="main" and .head_sha==$sha and .status=="completed"' >/dev/null
}
while IFS=$'\t' read -r run commit pattern dest; do
  identity "$run" "$commit"
  gh run download "$run" --pattern "$pattern" --dir "$dest"
done < <(jq -r '.inputs[]|[.run,.commit,.pattern,.dest]|@tsv' <<< "$SPEC")
run=$(jq -er .run <<< "$SPEC")
commit=$(jq -er .commit <<< "$SPEC")
identity "$run" "$commit"
gh run download "$run" --name "$(jq -er .artifact <<< "$SPEC")" --dir previous
export GITHUB_RUN_ID="$run" GITHUB_SHA="$commit"
id=$(jq -er .id <<< "$SPEC")
# Report-only transport variation: unified diff header mtimes are set by
# artifact extraction. Keep both original files, paths and every diff hunk.
compare_diagnostic_directory() {
  (cd previous && find . -type f | LC_ALL=C sort) > previous-files.txt
  (cd report && find . -type f | LC_ALL=C sort) > current-files.txt
  cmp previous-files.txt current-files.txt
  while IFS= read -r file; do
    case "$file" in
      *.diff)
        cmp <(sed -E '1,2{/^(---|\+\+\+) /s/\t.*$//;}' "previous/$file") <(sed -E '1,2{/^(---|\+\+\+) /s/\t.*$//;}' "report/$file");;
      *) cmp "previous/$file" "report/$file";;
    esac
  done < previous-files.txt
}
case "$id" in
  minimal-sdk)
    bash scripts/verify-assembly-evidence.sh evidence linux-minimal '' ''
    bash scripts/compare-minimal-sdk.sh
    nix eval --json --file ci/retry-holds.nix > retry-holds.json
    python3 scripts/classify-minimal-results.py
    diff -r previous report;;
  retarget-sdk|research-sdk)
    family=${id%-sdk}
    export MATRIX=$(jq -c .matrix "evidence/$family-assembly-plan/plan.json")
    bash scripts/verify-assembly-evidence.sh evidence "$family" '' ''
    bash "scripts/compare-$id.sh"
    cmp previous/report.tsv report.tsv;;
  minimal-cross-host)
    bash "scripts/compare-$id.sh"
    diff -r previous report;;
  minimal-sdk-isolation|generated-c)
    bash "scripts/compare-$id.sh"
    compare_diagnostic_directory;;
  apple-canonical)
    # The immutable original is missing simulator replica 2. Preserve its
    # failure exit and all rows, rather than converting it to a pass.
    export MATRIX='{"include":[{"target":"arm64-apple-ios17.0","replica":1},{"target":"x86_64-apple-ios17.0-simulator","replica":1}]}'
    rc=0
    bash scripts/compare-apple-canonical.sh || rc=$?
    test "$rc" = 1
    cmp previous/report.tsv report.tsv;;
  clean-classic)
    export CLEAN_PREFIX=clean-classic CLEAN_FIRST_ROUTE=classic
    for target in arm64-apple-ios17.0 x86_64-apple-ios17.0-simulator; do
      for replica in 1 2; do
        bash -c 'source scripts/evidence-common.sh; verify_envelope "$1" clean-link-v1 "$2"' _ "evidence/$CLEAN_PREFIX-$target-$replica" "$replica"
      done
    done
    python3 scripts/handmade-classic-clean-compare.py
    cmp previous/report.tsv report.tsv
    python3 scripts/classify-linker-results.py clean report.tsv linker-test-report
    if [ -d previous/linker-test-report ]; then diff -r previous/linker-test-report linker-test-report; fi;;
  *) exit 2;;
esac
echo "Historical comparator report parity: $id (not fresh qualification)" >> "$GITHUB_STEP_SUMMARY"
