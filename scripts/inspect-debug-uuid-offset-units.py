"""Evaluate region-offset/length units and signed tail boundaries using native holdouts."""
import hashlib,json,struct,itertools,runpy
from pathlib import Path
m=runpy.run_path("scripts/handmade-mold-uuid.py")
d=runpy.run_path("scripts/verify-debug-uuid-rule.py")
sha=d["sha"]; stamp=d["stamp"]; digest=d["region_digest"]
def test(b):
    uid,off,_,_,sig=m["info"](b)
    raw=b[:off]+bytes(16)+b[off+16:sig]+bytes(len(b)-sig)
    p=32;headers=[];cs=None;sym=None;install=None;dys=None
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,size=struct.unpack_from("<II",b,p)
        if cmd==0x19 and b[p+8:p+24].rstrip(b"\0")==b"__LINKEDIT":headers.append((p,p+size))
        if cmd==2:headers.append((p,p+size));sym=struct.unpack_from("<4I",b,p+8)
        if cmd==0xb:dys=(p,p+size)
        if cmd==0x1d:cs=(p,p+size)
        if cmd==0xd:
            at=struct.unpack_from("<I",b,p+8)[0];install=b[p+at:p+size].split(b"\0",1)[0]
        p+=size
    so,n,st,ss=sym
    ents=[struct.unpack_from("<IBBHQ",b,so+16*i) for i in range(n)]
    ids=[i for i,e in enumerate(ents) if e[1]&0xe0]
    regular={e[0] for e in ents if not e[1]&0xe0}
    start=st+min(e[0] for e in ents if e[1]&0xe0 and e[0]>1 and e[0] not in regular)
    salt=b"/"+(install.rsplit(b"/",1)[-1] if install else b"fixture")
    hits=[]
    # Unit ambiguity: nlist index vs byte offset, count vs end index.
    for firstunit,lastunit,lengthmode,endmode,cmdmode in itertools.product((0,1,16),(1,16),("count","end-index"),("file","string","signature"),("base","codesig","dysym","both")):
        a=so+min(ids)*firstunit
        z=(a+len(ids)*lastunit if lengthmode=="count" else so+(max(ids)+1)*lastunit)
        tail={"file":len(raw),"string":st+ss,"signature":sig}[endmode]
        ranges=headers+[(a,z),(start,tail)]
        if cmdmode in ("codesig","both") and cs:ranges.append(cs)
        if cmdmode in ("dysym","both") and dys:ranges.append(dys)
        if a>=z or start>=tail:continue
        parts=[];last=0
        for x,y in sorted(ranges):
            if x<last or y>len(raw):break
            if x>last:parts.append(raw[last:x])
            last=y
        else:
            if last<len(raw):parts.append(raw[last:])
            if stamp(sha(salt+b"".join(digest(p) for p in parts)))==uid:
                hits.append([firstunit,lastunit,lengthmode,endmode,cmdmode])
    return hits
rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
    for size in (0,49152):
        for kind in ("executable","dylib","bundle"):
            for mode in ("debug","debug-alternate","debug-signed"):
                blobs=[]
                for r in (1,2):
                    p=Path(f"inputs/native-uuid-debug-holdout-{r}/{lane}/size{size}/{kind}/{mode}/fixture")
                    b=p.read_bytes();assert sha(b).hex()==(p.parent/"SHA256SUMS").read_text().split()[0];blobs.append(b)
                assert blobs[0]==blobs[1]
                row={"lane":lane,"size":size,"kind":kind,"mode":mode,"hits":test(blobs[0])}
                rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==54
for mode in ("debug","debug-alternate","debug-signed"):
    subset=[r for r in rows if r["mode"]==mode]
    common=set.intersection(*(set(tuple(h) for h in r["hits"]) for r in subset))
    print("Mode",mode,"matches",sum(bool(r["hits"]) for r in subset),"of",len(subset),"common",sorted(common))
Path("report").mkdir(exist_ok=True)
Path("report/debug-offset-rules.json").write_text(json.dumps(rows,indent=2)+"\n")
