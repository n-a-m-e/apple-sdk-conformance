#!/usr/bin/env bash
# Shared strict comparison for finished and in-flight matrices. Missing replicas are not matches.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
mkdir -p report
printf 'tool\ttarget\tsdk\tclassification\tvariant\treplica1\treplica2\treproducible\tvs-native-modern\tvs-native-classic\tsha256\tqualification\n' > report/results.tsv
for target in ${COMPARE_TARGETS:-arm64-apple-ios17.0 x86_64-apple-ios17.0-simulator}; do
  a="results/alternative-$TOOL--$target-1"; b="results/alternative-$TOOL--$target-2"
  x="native/native-tools-$target-1"; y="native/native-tools-$target-2"
  native_ok=yes
  same_contract native-linker-reference "$x" "$y" || native_ok=no
  for d in "$x" "$y"; do verify_payload "$d/default"; done
  classic_ok=no
  if [ "$(same "$x/classic/payload.tar" "$y/classic/payload.tar")" = identical ]; then
    for d in "$x" "$y"; do verify_payload "$d/classic"; done
    classic_ok=yes
  fi
  if [ ! -f "$a/report.tsv" ] || [ ! -f "$b/report.tsv" ]; then
    printf '%s\t%s\t-\t-\t-\t%s\t%s\tmissing\tnot-comparable\tnot-comparable\t-\tincomplete\n' "$TOOL" "$target" "$(cat "$a/setup-status.txt" 2>/dev/null || echo missing)" "$(cat "$b/setup-status.txt" 2>/dev/null || echo missing)" >> report/results.tsv
    continue
  fi
  tools_ok=yes
  same_contract alternative-tool "$a" "$b" || tools_ok=no
  # Shared host-package sweeps must prove the exact same imported linker,
  # not only the same version banner. Historical local builds retain their
  # original input/provenance interpretation.
  if [ -f "$a/shared-linker-store-path.txt" ] || [ -f "$b/shared-linker-store-path.txt" ]; then
    same_contract shared-linker "$a" "$b" || tools_ok=no
  fi
  for d in "$a" "$b"; do
    [ "$(same "$d/profile.json" "$x/profile.json")" = identical ] || tools_ok=no
    [ "$(same "$d/source-hash.txt" "$x/source-hash.txt")" = identical ] || tools_ok=no
  done
  # Use union of observed keys; never drop a lane missing from a replica.
  { tail -n +2 "$a/report.tsv"; tail -n +2 "$b/report.tsv"; } | cut -f1-3 | sort -u |
  while IFS=$'\t' read -r sdk class variant; do
    status() { awk -F '\t' -v s="$sdk" -v c="$class" -v v="$variant" '$1==s && $2==c && $3==v {print $4;found=1;exit} END{if(!found)print "missing"}' "$1"; }
    sa=$(status "$a/report.tsv"); sb=$(status "$b/report.tsv")
    p="$a/$sdk/$variant"; q="$b/$sdk/$variant"
    pair=not-comparable; modern=not-comparable; classic=not-comparable; hash=-; qual=diagnostic
    if [ "$sa" = linked ] && [ "$sb" = linked ]; then
      for d in "$p" "$q"; do verify_payload "$d"; verify_manifest "$d" inputs.sha256; done
      pair=$(same "$p/payload.tar" "$q/payload.tar")
      if [ "$pair" = identical ]; then
        if [ "$tools_ok" != yes ] || [ "$(same "$p/inputs.sha256" "$q/inputs.sha256")" != identical ]; then
          pair=inputs-or-tool-provenance-differ
        else
          hash=$(sha256sum "$p/payload.tar" | cut -d' ' -f1)
          if [ "$native_ok" = yes ]; then modern=$(same "$p/payload.tar" "$x/default/payload.tar"); fi
          if [ "$classic_ok" = yes ]; then classic=$(same "$p/payload.tar" "$x/classic/payload.tar"); fi
          if [ "$modern" = identical ]; then qual=modern-match-needs-fresh-build; fi
          if [ "$classic" = identical ] && [ "$modern" != identical ]; then qual=classic-match-needs-fresh-build; fi
          if [[ "$class" = shared-object* || "$class" = *mixed-stub* ]]; then qual=control-only; fi
        fi
      fi
      if [ "$modern" = different ]; then
        diff -u "$x/default/macho.txt" "$p/macho.txt" > "report/$target--$sdk--$variant.diff" || true
      fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$TOOL" "$target" "$sdk" "$class" "$variant" "$sa" "$sb" "$pair" "$modern" "$classic" "$hash" "$qual" >> report/results.tsv
  done
done
python3 - <<'PY' | tee report/byte-differences.tsv
import csv, os, struct, tarfile
from pathlib import Path
def read(p):
    with tarfile.open(p) as t:
        return t.extractfile('handmade-ios.app/handmade-ios').read()
def regions(b):
    assert b[:4]==b'\xcf\xfa\xed\xfe'
    pos=32; result={}
    for _ in range(struct.unpack_from('<I',b,16)[0]):
        cmd,size=struct.unpack_from('<II',b,pos)
        assert size>=8 and pos+size<=len(b)
        if cmd in (0x1b,0x32): result[cmd]=(pos,pos+size)
        pos+=size
    return result
print('tool\ttarget\tsdk\tclassification\tvariant\tnative-size\tcandidate-size\tbyte-differences\toutside-uuid-build-version\tuuid-bytes\tbuild-version-bytes')
for row in csv.DictReader(open('report/results.tsv'),delimiter='\t'):
    if row['reproducible']!='identical' or row['vs-native-modern'] not in ('different','identical'): continue
    target,sdk,variant,tool=(row[k] for k in ('target','sdk','variant','tool'))
    a=read(Path(f'native/native-tools-{target}-1/default/payload.tar'))
    b=read(Path(f'results/alternative-{tool}--{target}-1/{sdk}/{variant}/payload.tar'))
    ra,rb=regions(a),regions(b)
    diffs=[i for i,(x,y) in enumerate(zip(a,b)) if x!=y]
    total=len(diffs)+abs(len(a)-len(b))
    counts=[]
    for cmd in (0x1b,0x32):
        if cmd in ra and ra.get(cmd)==rb.get(cmd):
            lo,hi=ra[cmd]; counts.append(sum(lo<=i<hi for i in diffs))
        else: counts.append(None)
    outside=total-sum(counts) if None not in counts else 'layout-different'
    print(tool,target,sdk,row['classification'],variant,len(a),len(b),total,outside,*[x if x is not None else 'layout-different' for x in counts],sep='\t')
PY
python3 - <<'PY' > report/build-tool-metadata.json
import csv, json, runpy, tarfile
from pathlib import Path
decode=runpy.run_path("scripts/macho-build-metadata.py")["build_metadata"]
def read(p):
    with tarfile.open(p) as t: return t.extractfile("handmade-ios.app/handmade-ios").read()
rows=[]
for r in csv.DictReader(open("report/results.tsv"),delimiter="\t"):
    tool,target,sdk,variant=(r[k] for k in ("tool","target","sdk","variant"))
    row={k:r[k] for k in ("tool","target","sdk","classification","variant","reproducible")}
    if r["reproducible"]=="identical":
        row["candidate"]=decode(read(Path(f"results/alternative-{tool}--{target}-1/{sdk}/{variant}/payload.tar")))
        row["nativeModern"]=decode(read(Path(f"native/native-tools-{target}-1/default/payload.tar")))
    rows.append(row)
print(json.dumps(rows,indent=2))
PY
cat report/results.tsv
{ echo '## Independent linker diagnostic relinks'; echo '~~~'; cat report/results.tsv; echo '~~~'; } >> "$GITHUB_STEP_SUMMARY"
