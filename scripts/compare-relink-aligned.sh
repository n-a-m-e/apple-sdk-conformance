#!/usr/bin/env bash
set -euo pipefail
source scripts/evidence-common.sh
printf 'sdk\toriginal-pair\tobject-vs-apple\taligned-pair\taligned-vs-apple\n' > report.tsv
for sdk in bitten-darwin graphics-gd osxcross-open zig-darwin; do
  a="results/relink-$sdk-1"; b="results/relink-$sdk-2"
  if [ ! -d "$a" ] && [ ! -d "$b" ]; then continue; fi
  original=$(same "$a/original-payload.tar" "$b/original-payload.tar")
  obj=$(same "$a/main.o" "$a/apple-main.o")
  pair=$(same "$a/aligned/payload.tar" "$b/aligned/payload.tar")
  match=not-comparable
  if [ "$pair" = identical ] && [ "$original" = identical ]; then
    for d in "$a" "$b"; do verify_payload "$d/aligned"; verify_manifest "$d" inputs.sha256; done
    if same_contract aligned-relink "$a" "$b"; then
      match=$(same "$a/aligned/payload.tar" "$a/apple-payload.tar")
    fi
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$sdk" "$original" "$obj" "$pair" "$match" >> report.tsv
done
{ echo 'Metadata-aligned relink of previously independently compiled objects, not new clean full SDK builds. Graphics.gd is a composite SDK with unresolved provenance. OSXCross additionally excludes an executable-only synthetic export; its result is a separate corrected-input diagnostic. Zig uses its bundled macOS-derived stubs retargeted to the simulator; stub provenance is not independently established.'; echo '~~~'; cat report.tsv; echo '~~~'; } | tee -a "$GITHUB_STEP_SUMMARY"
