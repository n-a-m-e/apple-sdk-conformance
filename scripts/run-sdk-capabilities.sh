#!/usr/bin/env bash
set -euo pipefail
source scripts/dependencies.sh
mkdir -p capability-evidence
if [ "$SDK_ID" = apple ]; then
  sdkname=iphoneos
  if [ "$SDK_TARGET" = simulator ]; then sdkname=iphonesimulator; fi
  nix eval --json --file xcode-policy.nix > capability-evidence/xcode-policy.json
  bash scripts/select-official-xcode.sh capability-evidence/xcode-policy.json "$sdkname" strict
  cc=$(xcrun --sdk "$sdkname" --find clang)
  compiled=$(xcrun --sdk "$sdkname" --show-sdk-path)
  linked="$compiled"
  xcodebuild -version > capability-evidence/compiler-environment.txt
  if tapi=$(xcrun --find tapi 2>/dev/null); then export PROBE_TAPI="$tapi"; fi
else
  expr='import ./ci/sdk.nix { sdk = builtins.getEnv "SDK_ID"; target = builtins.getEnv "SDK_TARGET"; }'
  compiled=$(dependency_build sdk-compiled --impure --expr "($expr).compiled")
  linked=$(dependency_build sdk-linked --impure --expr "($expr).linked")
  cc="$(dependency_build clang --impure --expr 'import ./ci/compiler-package.nix { id = "llvm22-clang"; }')/bin/clang"
  export PROBE_LD="$(dependency_build lld --impure --expr 'import ./ci/linker-package.nix { id = "llvm22-upstream"; }')/bin/ld64.lld"
  if tapi=$(dependency_build tapi --impure --expr '(import ./ci/cctools-packages.nix {}).tapi'); then export PROBE_TAPI="$tapi/bin/tapi"; fi
  nix hash path "$compiled" > capability-evidence/compiled.nar
  nix hash path "$linked" > capability-evidence/linked.nar
  "$cc" --version > capability-evidence/compiler-environment.txt
fi
python3 scripts/sdk-capabilities.py "$cc" "$compiled" "$linked" "$TRIPLE"
(cd capability-evidence && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
