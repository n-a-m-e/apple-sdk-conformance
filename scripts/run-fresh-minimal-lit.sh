#!/usr/bin/env bash
# Narrow live pilot; never restore candidate application outputs.
set -euo pipefail
test "$SDK" = isim
test "$TARGET" = x86_64-apple-ios17.0-simulator
test -d "$SYSROOT"
test -f "$PLAN"
export FRESH_LIT_ROOT="$RUNNER_TEMP/lit-fresh"
mkdir -p "$FRESH_LIT_ROOT"
lit=$(nix build --no-link --print-out-paths "$NIXPKGS#python3Packages.lit")/bin/lit
"$lit" -v -j 1 --xunit-xml-output "$EVIDENCE/fresh-lit-results.xml" --time-tests tests/fresh-minimal
