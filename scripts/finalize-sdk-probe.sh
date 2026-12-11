#!/usr/bin/env bash
set -euo pipefail
if [ "$SCOPE" = macos-native ]; then
  for name in hello socket spawn; do test -s "$OUTPUT/$name"; done
else
  for name in AppDelegate SceneDelegate ViewController main; do test -s "$OUTPUT/$name.o"; done
fi
nix shell "$NIXPKGS#llvmPackages_22.llvm" -c bash -euc '
  for binary in "$OUTPUT/"*; do
    llvm-objdump --macho --private-headers "$binary" > "$EVIDENCE/$(basename "$binary").macho.txt"
  done
'
(cd "$OUTPUT" && sha256sum * > "$EVIDENCE/result.sha256")
tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf "$EVIDENCE/outputs.tar" -C "$OUTPUT" .
(cd "$EVIDENCE" && sha256sum outputs.tar > SHA256SUMS)
