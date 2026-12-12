#!/usr/bin/env bash
set -euo pipefail
source scripts/dependencies.sh
mkdir -p capability-evidence
if [ "$SDK_ID" = apple ]; then
  sdkname=iphoneos
  if [ "$SDK_TARGET" = simulator ]; then sdkname=iphonesimulator; fi
  nix eval --json --file xcode-policy.nix > capability-evidence/xcode-policy.json
  bash scripts/select-official-xcode.sh capability-evidence/xcode-policy.json "$sdkname"
  cc=$(xcrun --sdk "$sdkname" --find clang)
  compiled=$(xcrun --sdk "$sdkname" --show-sdk-path)
  linked="$compiled"
  xcodebuild -version > capability-evidence/compiler-environment.txt
  if tapi=$(xcrun --find tapi 2>/dev/null); then export PROBE_TAPI="$tapi"; fi
else
  compiled=$(dependency_package sdk-compiled "sdk-$SDK_ID-$SDK_TARGET-compiled")
  linked=$(dependency_package sdk-linked "sdk-$SDK_ID-$SDK_TARGET-linked")
  cc="$(dependency_package clang llvm22-clang)/bin/clang"
  export PROBE_LD="$(dependency_package lld llvm22-upstream)/bin/ld64.lld"
  if tapi=$(dependency_package tapi tapi) && test -x "$tapi/bin/tapi"; then export PROBE_TAPI="$tapi/bin/tapi"; fi
  nix hash path "$compiled" > capability-evidence/compiled.nar
  nix hash path "$linked" > capability-evidence/linked.nar
  "$cc" --version > capability-evidence/compiler-environment.txt
fi
# Record the actual optional stub parser identity without exporting SDK contents.
if [ -n "${PROBE_TAPI:-}" ]; then
  sha256sum "$PROBE_TAPI" | awk '{print $1}' > capability-evidence/tapi.sha256
  { "$PROBE_TAPI" --version || true; } > capability-evidence/tapi-version.txt 2>&1
fi
python3 scripts/sdk-capabilities.py "$cc" "$compiled" "$linked" "$TRIPLE"
(cd capability-evidence && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
