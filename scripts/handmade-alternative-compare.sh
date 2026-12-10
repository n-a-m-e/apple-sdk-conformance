#!/usr/bin/env bash
# Shared strict comparison for finished and in-flight matrices. Missing replicas are not matches.
set -euo pipefail
mkdir -p report
printf 'tool\ttarget\tsdk\tclassification\tvariant\treplica1\treplica2\treproducible\tvs-native-modern\tvs-native-classic\tsha256\tqualification\n' > report/results.tsv
same() { if [ ! -f "$1" ] || [ ! -f "$2" ]; then echo missing; elif cmp -s "$1" "$2"; then echo identical; else echo different; fi; }
for target in ${COMPARE_TARGETS:-arm64-apple-ios17.0 x86_64-apple-ios17.0-simulator}; do
  a="results/alternative-$TOOL--$target-1"; b="results/alternative-$TOOL--$target-2"
  x="native/native-tools-$target-1"; y="native/native-tools-$target-2"
  native_ok=yes
  for f in profile.json source-hash.txt xcode.txt sdk.txt compiler.txt linker.txt main.o default/payload.tar; do
    [ "$(same "$x/$f" "$y/$f")" = identical ] || native_ok=no
  done
  for d in "$x" "$y"; do (cd "$d/default" && sha256sum -c SHA256SUMS); done
  classic_ok=no
  if [ "$(same "$x/classic/payload.tar" "$y/classic/payload.tar")" = identical ]; then
    for d in "$x" "$y"; do (cd "$d/classic" && sha256sum -c SHA256SUMS); done
    classic_ok=yes
  fi
  if [ ! -f "$a/report.tsv" ] || [ ! -f "$b/report.tsv" ]; then
    printf '%s\t%s\t-\t-\t-\t%s\t%s\tmissing\tnot-comparable\tnot-comparable\t-\tincomplete\n' "$TOOL" "$target" "$(cat "$a/setup-status.txt" 2>/dev/null || echo missing)" "$(cat "$b/setup-status.txt" 2>/dev/null || echo missing)" >> report/results.tsv
    continue
  fi
  tools_ok=yes
  for f in tool.json profile.json source-hash.txt compiler.txt linker-version.txt switches.txt; do
    [ "$(same "$a/$f" "$b/$f")" = identical ] || tools_ok=no
  done
  # Shared host-package sweeps must prove the exact same imported linker,
  # not only the same version banner. Historical local builds retain their
  # original input/provenance interpretation.
  if [ -f "$a/shared-linker-store-path.txt" ] || [ -f "$b/shared-linker-store-path.txt" ]; then
    for f in shared-linker-store-path.txt linker.sha256; do
      [ "$(same "$a/$f" "$b/$f")" = identical ] || tools_ok=no
    done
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
      for d in "$p" "$q"; do (cd "$d" && sha256sum -c SHA256SUMS && sha256sum -c inputs.sha256); done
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
cat report/results.tsv
{ echo '## Independent linker diagnostic relinks'; echo '~~~'; cat report/results.tsv; echo '~~~'; } >> "$GITHUB_STEP_SUMMARY"
