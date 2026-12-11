"""Validate original Handmade C and larger native unsigned controls without output changes."""
import hashlib,json,runpy
from pathlib import Path
m=runpy.run_path("scripts/handmade-mold-uuid.py")
sha=lambda b:hashlib.sha256(b).digest()
def stamp(d):
    b=bytearray(d[:16]);b[6]=(b[6]&15)|48;b[8]=(b[8]&63)|128
    return bytes(b)
def check(b,name):
    uid,off,_,_,sig=m["info"](b)
    assert uid is not None
    raw=b[:off]+bytes(16)+b[off+16:sig]
    leaves=[sha(raw[i:i+16384]) for i in range(0,len(raw),16384)]
    variants={"whole":sha(raw),"flat16KiB":sha(b"".join(leaves))}
    for group in (8,16,32,64):
        groups=[sha(b"".join(leaves[i:i+group])) for i in range(0,len(leaves),group)]
        variants[f"group{group}-flat"]=b"".join(groups)
        variants[f"group{group}-nested"]=sha(b"".join(groups))
    return {"bytes":len(b),"domainBytes":len(raw),"sha256":sha(b).hex(),"matches":[k for k,v in variants.items() if stamp(sha(b"/"+name+v))==uid],"recoveredFormula":m["recovered_uuid"](b,name)==uid}
root=Path("inputs")
rows=[]
for lane in ("device","simulator"):
    a,b=[m["unpack"](root/f"{lane}-{r}"/"default"/"payload.tar") for r in (1,2)]
    assert a==b
    row=check(a,b"handmade-ios");row["lane"]=lane;rows.append(row);print(json.dumps(row),flush=True)
assert all(r["recoveredFormula"] for r in rows), "Original Handmade C UUID formula mismatch"
Path("report").mkdir(exist_ok=True)
Path("report/handmade-uuid.json").write_text(json.dumps(rows,indent=2)+"\n")
