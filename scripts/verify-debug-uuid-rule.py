"""Check a measured modern debug-region rule on all prior independent native controls.

The observed exclusion length is the number of STABS entries in bytes,
not the size of all STABS nlists. This is an empirical hypothesis.
"""
import hashlib,json,runpy,struct
from pathlib import Path
m=runpy.run_path("scripts/handmade-mold-uuid.py")
info=m["info"]
sha=lambda x:hashlib.sha256(x).digest()
def stamp(d):
    u=bytearray(d[:16]);u[6]=(u[6]&15)|48;u[8]=(u[8]&63)|128
    return bytes(u)
def region_digest(b):
    return sha(b) if len(b)<32768 else sha(b"".join(sha(b[i:i+16384]) for i in range(0,len(b),16384)))
def predict(b,leaf,allow_signed=False):
    uid,off,_,_,sig=info(b)
    assert uid is not None and (allow_signed or sig==len(b))
    raw=b[:off]+bytes(16)+b[off+16:sig]+bytes(len(b)-sig)
    p=32;excluded=[];sym=None;install=None
    for _ in range(struct.unpack_from("<I",raw,16)[0]):
        cmd,size=struct.unpack_from("<II",raw,p)
        if cmd==0x19 and raw[p+8:p+24].rstrip(b"\0")==b"__LINKEDIT":
            excluded.append((p,p+size))
        if cmd==0x2:
            excluded.append((p,p+size));sym=struct.unpack_from("<4I",raw,p+8)
        if cmd==0xd:
            ix=struct.unpack_from("<I",raw,p+8)[0]
            install=raw[p+ix:p+size].split(b"\0",1)[0]
        p+=size
    assert sym is not None
    so,n,st,ss=sym
    entries=[struct.unpack_from("<IBBHQ",raw,so+16*i) for i in range(n)]
    stab_indices=[i for i,e in enumerate(entries) if e[1]&0xe0]
    assert stab_indices
    regular_offsets={e[0] for e in entries if not e[1]&0xe0}
    debug_offsets=[e[0] for e in entries if e[1]&0xe0 and e[0]>1 and e[0] not in regular_offsets]
    assert debug_offsets
    # Observed modern linker uses entry indices/counts as byte offsets/lengths.
    excluded.append((so+min(stab_indices),so+min(stab_indices)+len(stab_indices)))
    # Preserve any trailing zero-reserved code-signature domain.
    excluded.append((st+min(debug_offsets),st+ss))
    excluded.sort()
    regions=[];last=0
    for a,z in excluded:
        assert last<=a<=z<=len(raw)
        if a>last:regions.append((last,a))
        last=z
    if last<len(raw):regions.append((last,len(raw)))
    salt=b"/"+(install.rsplit(b"/",1)[-1] if install else leaf)
    computed=stamp(sha(salt+b"".join(region_digest(raw[a:z]) for a,z in regions)))
    return {"uuidMatches":computed==uid,"regions":regions,"excluded":excluded,"stabs":len(stab_indices),"firstStabIndex":min(stab_indices),"osoValues":[e[4] for e in entries if e[1]==0x66],"debugStringStart":st+min(debug_offsets),"bytes":len(b)}
def main():
    rows=[]
    for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
        for size in (0,49152):
            for kind in ("executable","dylib","bundle"):
                for mode in ("debug","debug-alternate"):
                    blobs=[]
                    for r in (1,2):
                        p=Path(f"inputs/native-uuid-kinds-{r}/{lane}/size{size}/{kind}/{mode}/fixture")
                        b=p.read_bytes()
                        assert sha(b).hex()==(p.parent/"SHA256SUMS").read_text().split()[0]
                        blobs.append(b)
                    assert blobs[0]==blobs[1]
                    row=predict(blobs[0],b"fixture")
                    row.update(lane=lane,size=size,kind=kind,mode=mode)
                    rows.append(row);print(json.dumps(row),flush=True)
    assert len(rows)==36
    Path("report").mkdir(exist_ok=True)
    Path("report/debug-uuid-rule.json").write_text(json.dumps(rows,indent=2)+"\n")
    print("Debug region rule matches",sum(r["uuidMatches"] for r in rows),"of",len(rows))
    assert all(r["uuidMatches"] for r in rows),"Rule is not general across archived debug cohort"
if __name__=="__main__":main()
