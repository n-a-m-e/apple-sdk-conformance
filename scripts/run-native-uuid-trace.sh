#!/usr/bin/env bash
# Native observations only; no modified linker, SDK export, or candidate rewriting.
set -euo pipefail
source scripts/evidence-common.sh
mkdir -p evidence
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
linker=$(xcrun --find ld)
"$linker" -version_details > evidence/linker.txt 2>&1 || "$linker" -v > evidence/linker.txt 2>&1
shasum -a 256 "$linker" > evidence/linker.sha256
xcrun nm -nm "$linker" > "$RUNNER_TEMP/uuid-linker-symbols.txt"
# Capture only bounded named-function diagnostics, never the installed binary.
python3 scripts/select-uuid-symbol-ranges.py "$RUNNER_TEMP/uuid-linker-symbols.txt" > evidence/ranges.json
python3 - "$linker" <<'PY'
import json,subprocess,sys
from pathlib import Path
ranges=json.loads(Path("evidence/ranges.json").read_text())
for i,r in enumerate(ranges):
    cmd=["xcrun","lldb","--batch","-o",f'target create "{sys.argv[1]}"',"-o",f'disassemble --start-address {r["start"]:#x} --end-address {r["end"]:#x}']
    result=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=60)
    path=Path(f"evidence/function-{i}.txt")
    path.write_text(result.stdout)
    print(r["name"],hex(r["start"]),hex(r["end"]),"disassembly exit",result.returncode,flush=True)
    # Preserve relevant branch, immediate and digest-call clues in CI logs.
    for line in result.stdout.splitlines():
        if any(s in line.lower() for s in ("sha256","ccdigest","dispatch","0x8000","0x4000","0x10000","getuuidcontentregions","updatecontentuuid","0x20, lsl","0x40000")):
            print(line[:500])
PY
trace_link() {
  # Ordinary debugging of our own child process. If the OS refuses, retain
  # the refusal; no re-signing, entitlement modification or security bypass.
  python3 - "$linker" "$out" "${common[@]}" <<'PY'
import json,os,subprocess,sys
from pathlib import Path
linker,out,*args=sys.argv[1:]
out=Path(out)
env=os.environ.copy()
env["UUID_TRACE_SPEC"]=json.dumps({"linker":linker,"args":args,"output":str(out),"globalLeaf":os.environ.get("UUID_DEBUG_TRACE")=="1"})
try:
    result=subprocess.run(["xcrun","lldb","--batch","-o","command script import scripts/trace_native_uuid.py","-o","uuid-observe"],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=100)
    (out/"debugger.txt").write_text(result.stdout)
    print("fixture",out.name,"debugger exit",result.returncode,flush=True)
    print(result.stdout[-12000:],flush=True)
except subprocess.TimeoutExpired as e:
    (out/"debugger.txt").write_bytes(e.stdout or b"")
    print("fixture",out.name,"debugger timed out",flush=True)
PY
  if [ -f "$out/fixture" ]; then (cd "$out" && shasum -a 256 fixture > SHA256SUMS); fi
}

if [ "${UUID_MULTI_DEBUG_TRACE:-0}" = 1 ]; then
  unset ZERO_AR_DATE
  download_pinned_artifact 48784049518 f80493f4e4daa7e0948fd9d97c2bb394a6ba6cd1 name "native-uuid-debug-holdout-$REPLICA" native
  for size in 0 49152; do
    for mode in debug debug-alternate debug-signed; do
      original="native/x86_64-ios-simulator/size$size"
      out="$PWD/evidence/size$size/$mode"; mkdir -p "$out"
      (cd "$original/executable/$mode" && shasum -a 256 -c SHA256SUMS)
      cp "$original/executable/$mode/fixture" "$out/original"
      (cd "$out" && shasum -a 256 original > original.sha256)
      object=debug.o; timestamp=200001010000
      if [ "$mode" = debug-alternate ]; then object=alternate-debug-longer-name.o; timestamp=202001010000; fi
      (cd "$original" && shasum -a 256 -c inputs.sha256)
      cp "$original/$object" "$original/helper-debug.o" "$out/"
      touch -t "$timestamp" "$out/$object"
      touch -t 201001010000 "$out/helper-debug.o"
      root=$(xcrun --sdk iphonesimulator --show-sdk-path)
      version=$(xcrun --sdk iphonesimulator --show-sdk-version)
      signing=-no_adhoc_codesign
      if [ "$mode" = debug-signed ]; then signing=-adhoc_codesign; fi
      common=(-arch x86_64 -platform_version ios-simulator 17.0 "$version" -syslibroot "$root" -lSystem -e _main "$signing" -oso_prefix "$out/" "$out/$object" "$out/helper-debug.o" -o "$out/fixture")
      trace_link
    done
  done
elif [ "${UUID_DEBUG_TRACE:-0}" = 1 ]; then
  download_pinned_artifact 48781911979 8ac1b5ba57c770cc6fb0b485708137002a781d52 name "native-uuid-kinds-$REPLICA" native
  for size in 0 49152; do
    for mode in debug debug-alternate; do
      original="native/x86_64-ios-simulator/size$size"
      out="$PWD/evidence/size$size/$mode"; mkdir -p "$out"
      (cd "$original/executable/$mode" && shasum -a 256 -c SHA256SUMS)
      cp "$original/executable/$mode/fixture" "$out/original"
      (cd "$out" && shasum -a 256 original > original.sha256)
      object=debug.o; timestamp=200001010000
      if [ "$mode" = debug-alternate ]; then object=alternate-debug-longer-name.o; timestamp=202001010000; fi
      (cd "$original" && shasum -a 256 -c inputs.sha256)
      cp "$original/$object" "$out/$object"
      touch -t "$timestamp" "$out/$object"
      root=$(xcrun --sdk iphonesimulator --show-sdk-path)
      version=$(xcrun --sdk iphonesimulator --show-sdk-version)
      common=(-arch x86_64 -platform_version ios-simulator 17.0 "$version" -syslibroot "$root" -lSystem -e _main -no_adhoc_codesign -oso_prefix "$out/" "$out/$object" -o "$out/fixture")
      trace_link
    done
  done
else
root=$(xcrun --sdk iphonesimulator --show-sdk-path)
version=$(xcrun --sdk iphonesimulator --show-sdk-version)
download_pinned_artifact 48731075523 dc034e714f3ebe190c22b6ecda6beea232f4d8e6 name "native-uuid-linkedit-$REPLICA" native
for n in 462 463 464; do
  original="native/x86_64-ios-simulator/symbols$n"
  out="$PWD/evidence/symbols$n"; mkdir -p "$out"
  test "$(sed -n '4p' "$original/profile.txt")" = "$version"
  (cd "$original/default" && shasum -a 256 -c SHA256SUMS)
  cp "$original/default/fixture" "$out/original"
  (cd "$out" && shasum -a 256 original > original.sha256)
  cp "$original/main.o" "$out/main.o"
  unset RC_UUID_SALT
  common=(-arch x86_64 -platform_version ios-simulator 17.0 "$version" -syslibroot "$root" -lSystem -e _main -no_adhoc_codesign "$out/main.o" -o "$out/fixture")
  trace_link
done
fi
