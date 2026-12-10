#!/usr/bin/env bash
# Record the original compiler object without transforming it.
set -euo pipefail
out=$1
test -s "$out/main.o"
(cd "$out" && sha256sum main.o > object.sha256)
llvm-nm -u "$out/main.o" > "$out/imports.txt"
llvm-objdump --macho --private-headers "$out/main.o" > "$out/object-headers.txt"
