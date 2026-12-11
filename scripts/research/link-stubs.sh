#!/usr/bin/env bash
# Original Link identical upstream reference object with candidate's own stubs implementation; environment supplied by caller.
set -euo pipefail
mkdir -p evidence/stubs
if [ "$MODE" = silk-linker ]; then
  # Serialize the pre-existing upstream fixed export table, NOT the
  # reference object's imports. This is a port of the stub's data
  # serialization, not execution of the Silk compiler.
  python3 - <<'PY'
import re, pathlib
p=pathlib.Path("source/compiler/src/driver/DarwinLink.silk").read_text()
def names(n):
    m=re.search(r"fn "+n+r"\(\).*?\breturn\s+\"\"\"(.*?)\"\"\"",p,re.S)
    assert m, n
    return m.group(1).split()
v=re.search(r"current-version: (\d+(?:\.\d+)*)",p).group(1)
groups=[("arm64-macos, x86_64-macos","shared"),("arm64-macos","appleSilicon"),("x86_64-macos","intel")]
out="--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-macos, x86_64-macos ]\ninstall-name: '/usr/lib/libSystem.B.dylib'\ncurrent-version: "+v+"\nexports:\n"
for target,key in groups: out+="  - targets: [ "+target+" ]\n    symbols: [ "+", ".join(names(key))+" ]\n"
pathlib.Path("evidence/stubs/libSystem.tbd").write_text(out+"...\n")
PY
elif [ "$MODE" = rust-fixture-linker ]; then
  # Extract the fixed literal from the upstream Rust test fixture,
  # never generate the symbol list from our application's imports.
  python3 - <<'PY'
import json, pathlib, re
p=pathlib.Path("source/compiler/linker/tests/macho_link.rs").read_text()
literals=re.findall(r'"(?:[^"\\]|\\.)*"',p)
stubs=[json.loads(s) for s in literals if s.startswith('"--- !tapi-tbd') and 'libSystem.B.dylib' in s]
assert len(stubs)==1, len(stubs)
pathlib.Path("evidence/stubs/libSystem.tbd").write_text(stubs[0])
PY
elif [ "$MODE" = zig-sdk ]; then
  cp evidence/zig-libSystem.tbd evidence/stubs/libSystem.tbd
elif [ "$MODE" = bitten-sdk ]; then
  cp source/build/sdk/libSystem.tbd evidence/stubs/libSystem.tbd
elif [ "$MODE" = stub-directory ] || [ "$MODE" = headers-and-stub ]; then
  index=0; if [ "$MODE" = headers-and-stub ]; then index=1; fi
  d="source/$(jq -er --argjson i "$index" '.[$i]' <<< "$PATHS")"
  if [ -f "$d" ]; then stub="$d"; else stub="$d/libSystem.tbd"; fi
  test -f "$stub"
  # Only the pre-existing fixed library description is a linker input.
  cp "$stub" evidence/stubs/libSystem.tbd
  sha256sum evidence/stubs/libSystem.tbd > evidence/stub.sha256
  llvm-nm -u reference/main.o > evidence/imports.txt
else
  cp -a source/lld/test/MachO/Inputs/iPhoneSimulator.sdk/usr/lib/. evidence/stubs/
fi
cp -a evidence/stubs evidence/retargeted
chmod -R u+w evidence/retargeted
if [ "$MODE" = zig-sdk ]; then
  # Retarget only actual architecture-matching macOS declarations.
  # Preserve any other entries; do not promote arm64e into arm64.
  # Wrapped targets lists span multiple lines in the Zig TBD.
  python3 - <<'PY'
import pathlib,re
p=pathlib.Path("evidence/retargeted/libSystem.tbd")
text=p.read_text()
def retarget(m):
    targets=[t.strip() for t in m.group(2).split(",") if t.strip()]
    replacements={"arm64-macos":"arm64-ios","x86_64-macos":"x86_64-ios-simulator"}
    targets=list(dict.fromkeys(replacements.get(t,t) for t in targets))
    return m.group(1)+"[ "+", ".join(targets)+" ]"
text,n=re.subn(r"(?m)(\btargets:[ \t]*)\[([^\]]+)\]",retarget,text)
assert n>0
p.write_text(text)
PY
  diff -u evidence/stubs/libSystem.tbd evidence/retargeted/libSystem.tbd > evidence/platform-input.diff || test "$?" = 1
else
  # Explicit platform-only diagnostic; keep original stub distinct.
  find evidence/retargeted -type f -name '*.tbd' -print0 | while IFS= read -r -d '' f; do
    sed -i -E '/targets:/ {s/arm64-macos/arm64-ios/g;s/x86_64-macos/x86_64-ios-simulator/g;}' "$f"
  done
fi
lane=device; if [[ "$TARGET" == *simulator ]]; then lane=simulator; fi
args=(-target "$TARGET" -nostdlib -fuse-ld=lld --ld-path="$(command -v ld64.lld)")
while IFS= read -r f; do args+=("$f"); done < <(jq -r --arg lane "$lane" '.unsignedFlags[], .platformFlags[$lane][]' evidence/profile.json)
app=$(jq -er .storePath evidence/application.json)
stages=(stubs retargeted)
if [ "$MODE" = zig-sdk ] && [ -f evidence/main.o ]; then
  cp -a evidence/stubs evidence/own-stubs
  cp -a evidence/retargeted evidence/own-retargeted
  stages+=(own-stubs own-retargeted)
fi
if { [ "$MODE" = bitten-sdk ] || [ "$MODE" = headers-and-stub ]; } && [ -f evidence/main.o ]; then
  cp -a evidence/stubs evidence/own-stubs
  cp -a evidence/retargeted evidence/own-retargeted
  stages+=(own-stubs own-retargeted)
fi
for stage in "${stages[@]}"; do
  d="evidence/$stage"
  mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  rc=0
  obj=reference/main.o
  if [[ "$stage" == own-* ]]; then obj=evidence/main.o; fi
  printf '%s\n' "$obj" > "$d/object-input.txt"
  clang "${args[@]}" -L "$d" "$obj" -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 || rc=$?
  echo "$rc" > "$d/link.exit"
  cat "$d/link.log"
  if [ "$rc" = 0 ]; then
    chmod 755 "$d/handmade-ios.app/handmade-ios"
    chmod 644 "$d/handmade-ios.app/Info.plist"
    llvm-objdump --macho --private-headers "$d/handmade-ios.app/handmade-ios" > "$d/macho.txt"
    if grep -q LC_CODE_SIGNATURE "$d/macho.txt"; then exit 1; fi
    bash scripts/package-canonical-app.sh evidence/profile.json "$d/handmade-ios.app" "$d"
    if cmp -s "$d/payload.tar" reference/payload.tar; then echo identical-to-generated; else echo different-from-generated; fi > "$d/comparison.txt"
  fi
done
original=$(cat evidence/stubs/link.exit)
retargeted=not-attempted
if [ -f evidence/retargeted/link.exit ]; then retargeted=$(cat evidence/retargeted/link.exit); fi
if [ "$MODE" = zig-sdk ]; then
  cp evidence/result.txt evidence/header-result.txt
  own=not-compiled
  if [ -f evidence/own-stubs/link.exit ]; then own=$(cat evidence/own-stubs/link.exit); fi
  own_retargeted=not-compiled
  if [ -f evidence/own-retargeted/link.exit ]; then own_retargeted=$(cat evidence/own-retargeted/link.exit); fi
  printf 'own-header:%s,own-original-link:%s,own-retargeted-link:%s,shared-object-original-link:%s,shared-object-retargeted-link:%s\n' "$(cat evidence/header-result.txt)" "$own" "$own_retargeted" "$original" "$retargeted" | tee evidence/result.txt
elif [ "$MODE" = bitten-sdk ] || [ "$MODE" = headers-and-stub ]; then
  cp evidence/result.txt evidence/header-result.txt
  own=not-compiled
  if [ -f evidence/own-retargeted/link.exit ]; then own=$(cat evidence/own-retargeted/link.exit); fi
  printf 'own-header:%s,own-retargeted-link:%s,shared-object-retargeted-link:%s\n' "$(cat evidence/header-result.txt)" "$own" "$retargeted" | tee evidence/result.txt
else
  printf 'shared-object-linker:original=%s,retargeted=%s\n' "$original" "$retargeted" | tee evidence/result.txt
fi
