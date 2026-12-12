#!/usr/bin/env bash
# Source this helper. Only DEVELOPER_DIR is exported to the caller.
set -euo pipefail
export DEVELOPER_DIR="$(jq -er .xcodePath "$1")"
(
  policy=$1 sdk=$2
  case "$sdk" in iphoneos|iphonesimulator) ;; *) exit 1;; esac
  test -d "$DEVELOPER_DIR"
  version=$(xcodebuild -version)
  grep -Fx "Xcode $(jq -er .xcodeVersion "$policy")" <<< "$version"
  grep -Fx "Build version $(jq -er .xcodeBuild "$policy")" <<< "$version"
  test "$(xcrun --sdk "$sdk" --show-sdk-version)" = "$(jq -er .iosSDKVersion "$policy")"
  # Simulator build identity is separately recorded by the caller.
  if [ "$sdk" = iphoneos ] && jq -e '.iosSDKBuild != null' "$policy" >/dev/null; then
    test "$(xcrun --sdk "$sdk" --show-sdk-build-version)" = "$(jq -er .iosSDKBuild "$policy")"
  fi
)
