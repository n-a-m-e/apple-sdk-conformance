#!/usr/bin/env bash
set -euo pipefail
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
mapfile -t strict < <(grep -v '^#' ci/actionlint-shellcheck.txt | grep -v '^$')
# All workflows, including new ones, receive structural checks.
mapfile -t workflows < <(git ls-files -- '.github/workflows/*.yml' '.github/workflows/*.yaml')
nix run "$nixpkgs#actionlint" -- -shellcheck= "${workflows[@]}"
nix run "$nixpkgs#actionlint" -- "${strict[@]}"
