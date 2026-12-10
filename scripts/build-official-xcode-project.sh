#!/usr/bin/env bash
# Common unsigned, generic iOS build; the upstream project/workspace and
# scheme stay untouched. Custom packers and target builds keep their route.
set -euo pipefail
kind=$1 path=$2 scheme=$3
case "$kind" in project|workspace) ;; *) exit 1;; esac
test -d "$path"
test -n "$scheme"
xcodebuild "-$kind" "$path" -scheme "$scheme" -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath "$BUILD_ROOT/derived" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
