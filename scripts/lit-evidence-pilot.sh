#!/usr/bin/env bash
set -euo pipefail
export LIT_EVIDENCE="$PWD/lit-evidence"
export LIT_EXEC_ROOT="$PWD/lit-execution"
mkdir -p "$LIT_EVIDENCE" "$LIT_EXEC_ROOT" plans/lit
nix eval --json --file ci/lit-evidence-sources.nix > plans/lit/sources.json
while IFS=$'\t' read -r run commit workflow artifact dest; do
  gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" | jq -e --arg repo "$GITHUB_REPOSITORY" --arg sha "$commit" --arg workflow ".github/workflows/$workflow" '.head_repository.full_name==$repo and .head_branch=="main" and .head_sha==$sha and .path==$workflow and .conclusion=="success"' >/dev/null
  if ! gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run/artifacts?per_page=100" | jq -e --arg artifact "$artifact" 'any(.artifacts[]; .name==$artifact and (.expired|not))' >/dev/null; then
    jq -n --arg run "$run" --arg artifact "$artifact" '{status:"unavailable",run:$run,artifact:$artifact,qualification:false}' > plans/lit/status.json
    echo "Historical evidence unavailable: $run / $artifact; no new replay result." | tee -a "$GITHUB_STEP_SUMMARY"
    test "${REQUIRE_HISTORICAL_LIT:-false}" != true
    exit 0
  fi
  gh run download "$run" -n "$artifact" -D "$LIT_EVIDENCE/$dest"
done < <(jq -r '.[]|[.run,.commit,.workflow,.artifact,.destination]|@tsv' plans/lit/sources.json)
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
nix shell "$nixpkgs#python3Packages.lit" "$nixpkgs#llvmPackages.llvm" -c lit -v --xunit-xml-output plans/lit/results.xml --time-tests tests/evidence
printf '{"status":"passed-replay","qualification":false}\n' > plans/lit/status.json
