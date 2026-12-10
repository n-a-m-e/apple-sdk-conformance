#!/usr/bin/env bash
# Select an already installed official Xcode, never download an SDK.
# The caller keeps its original build route and evidence filenames.
set -euo pipefail
policy=$1 sdk=$2 mode=$3
case "$sdk" in iphoneos|iphonesimulator) ;; *) exit 1;; esac
case "$mode" in strict|baseline) ;; *) exit 1;; esac
path=$(jq -er .xcodePath "$policy")
test -d "$path"
sudo xcode-select -s "$path"
if [ "$mode" = strict ]; then
  version=$(xcodebuild -version)
  grep -Fx "Xcode $(jq -er .xcodeVersion "$policy")" <<< "$version"
  grep -Fx "Build version $(jq -er .xcodeBuild "$policy")" <<< "$version"
  test "$(xcrun --sdk "$sdk" --show-sdk-version)" = "$(jq -er .iosSDKVersion "$policy")"
  # Device SDK build is pinned by the policy; simulator build is recorded
  # separately, since its build identifier need not equal iphoneos.
  if [ "$sdk" = iphoneos ] && jq -e '.iosSDKBuild != null' "$policy" >/dev/null; then
    test "$(xcrun --sdk "$sdk" --show-sdk-build-version)" = "$(jq -er .iosSDKBuild "$policy")"
  fi
fi
