#!/usr/bin/env bash
set -euo pipefail
export LIT_EVIDENCE="$PWD/lit-evidence"
export LIT_EXEC_ROOT="$PWD/lit-execution"
mkdir -p "$LIT_EVIDENCE" "$LIT_EXEC_ROOT" plans/lit
for pair in '48669997878 linux-minimal-isim--x86_64-apple-ios17.0-simulator-1 one' '48669997878 linux-minimal-isim--x86_64-apple-ios17.0-simulator-2 two' '48673582663 clean-classic-adoption-report classic'; do
  read -r run artifact dest <<< "$pair"
  gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" | jq -e --arg repo "$GITHUB_REPOSITORY" '.head_repository.full_name==$repo and .head_branch=="main" and .conclusion=="success"' >/dev/null
  gh run download "$run" -n "$artifact" -D "$LIT_EVIDENCE/$dest"
done
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
nix shell "$nixpkgs#python3Packages.lit" "$nixpkgs#llvmPackages.llvm" -c lit -v --xunit-xml-output plans/lit/results.xml --time-tests tests/evidence
