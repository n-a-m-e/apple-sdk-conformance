#!/usr/bin/env bash
# Original Probe original candidate headers without a fallback SDK implementation; environment supplied by caller.
set -euo pipefail
inc=source/$(jq -er '.[0]' <<< "$PATHS")
app=$(jq -er .storePath evidence/application.json)
# Keep pinned Clang intrinsic headers, but never host libc or another SDK.
args=(-target "$TARGET" -nostdlibinc -isystem "$inc")
while IFS= read -r f; do args+=("$f"); done < <(jq -r '.flags[], .metadataFlags[]' evidence/profile.json)
printf '%s\n' "${args[@]}" > evidence/flags.txt
rc=0
clang "${args[@]}" -c "$app/main.c" -o evidence/main.o > evidence/compile.log 2>&1 || rc=$?
echo "$rc" > evidence/compile.exit
cat evidence/compile.log
result=compile-failed
if [ "$rc" = 0 ]; then
  llvm-nm -u evidence/main.o > evidence/imports.txt
  sha256sum evidence/main.o > evidence/object.sha256
  result=object-different
  if cmp -s evidence/main.o reference/main.o; then result=object-identical; fi
fi
echo "$result" | tee evidence/result.txt
