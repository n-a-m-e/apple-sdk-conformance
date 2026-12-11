#!/usr/bin/env bash
# Original Resolve declared build policy and isolate variable inputs implementation; environment supplied by caller.
set -euo pipefail
root="$RUNNER_TEMP"
if [ "$PROFILE" != baseline ]; then
  root=$(nix eval --raw --file xcode-policy.nix buildRoot)
  test ! -e "$root"
  mkdir -p "$root" "$root/tmp" "$root/evidence"
  echo "EVIDENCE=$root/evidence" >> "$GITHUB_ENV"
  echo "TMPDIR=$root/tmp" >> "$GITHUB_ENV"
  nix eval --raw --file xcode-policy.nix "configurations.$PROFILE" > "$root/reproducible.xcconfig"
  nix eval --json --file xcode-policy.nix toolchain > "$root/toolchain.json"
  if [ "$REFERENCE" = day-showcase ]; then
    nix eval --json --file xcode-policy.nix dayToolchain | jq -s '.[0] * (.[1] | del(.iosSDKBuild)) | del(.iosSDKBuild)' "$root/toolchain.json" - > "$root/day-toolchain.json"
    mv "$root/day-toolchain.json" "$root/toolchain.json"
  fi
  touch "$root/gitconfig"
  nix eval --json --file xcode-policy.nix environment | jq -r 'to_entries[] | "\(.key)=\(.value)"' >> "$GITHUB_ENV"
  if [ "$EXPANDED" = true ]; then
    # A fixed explicit epoch for new references; no fabricated upstream timestamp.
    epoch=1
  else
    epoch=$(jq -er --arg ref "$REFERENCE" '.nodes[.nodes.root.inputs[$ref]].locked.lastModified' flake.lock)
  fi
  echo "SOURCE_DATE_EPOCH=$epoch" >> "$GITHUB_ENV"
  echo "XCODE_XCCONFIG_FILE=$root/reproducible.xcconfig" >> "$GITHUB_ENV"
  printf 'umask %s\n' "$(nix eval --raw --file xcode-policy.nix umask)" > "$root/build-shell.env"
  echo "BASH_ENV=$root/build-shell.env" >> "$GITHUB_ENV"
  echo "XCODE_PATH=$(jq -er .xcodePath "$root/toolchain.json")" >> "$GITHUB_ENV"
  echo "NIXPKGS=$(jq -er .nixpkgs "$root/toolchain.json")" >> "$GITHUB_ENV"
  cp "$root/reproducible.xcconfig" "$root/toolchain.json" "$root/build-shell.env" "$root/evidence/"
  {
    echo "profile=controlled"
    echo "sourceDateEpoch=$epoch"
    echo "buildRoot=$root"
    echo "TMPDIR=$root/tmp"
    echo "umask=$(nix eval --raw --file xcode-policy.nix umask)"
    nix eval --json --file xcode-policy.nix environment | jq -Sc .
    shasum -a 256 xcode-policy.nix flake.lock
    shasum -a 256 "$root/reproducible.xcconfig"
    jq -Sc . "$root/toolchain.json"
  } > "$root/evidence/declared-inputs.txt"
fi
echo "BUILD_ROOT=$root" >> "$GITHUB_ENV"
