#!/usr/bin/env bash
# Validate original llvm-objdump output, never modify the executable.
set -euo pipefail
target=$1 headers=$2 mode=$3
checks="$(dirname "$0")/../tests/evidence/unsigned-macho.check"
case "$target" in
  x86_64*simulator) platform=SIM; arch=ARCHX;;
  arm64*simulator) platform=SIM; arch=ARCHA;;
  arm64*) platform=DEV; arch=ARCHA;;
  armv7*) platform=LEGACY; arch=ARCHV;;
  *) echo "Unsupported target $target" >&2; exit 1;;
esac
if [ "$mode" = object ]; then
  FileCheck "$checks" --input-file="$headers" --check-prefix=OBJECT --ignore-case --implicit-check-not=LC_CODE_SIGNATURE
  FileCheck "$checks" --input-file="$headers" --check-prefix="$arch" --ignore-case
else
  FileCheck "$checks" --input-file="$headers" --check-prefix=EXEC --ignore-case --implicit-check-not=LC_CODE_SIGNATURE
  FileCheck "$checks" --input-file="$headers" --check-prefix="$platform" --ignore-case
  case "$mode" in
    arch) FileCheck "$checks" --input-file="$headers" --check-prefix="$arch" --ignore-case;;
    platform) ;;
    *) exit 1;;
  esac
fi
