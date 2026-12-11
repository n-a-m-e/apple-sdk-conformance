"""Use real native pairs to distinguish flat and grouped 16 KiB hashing above 256 KiB."""
import hashlib,json,runpy
from pathlib import Path
m=runpy.run_path("scripts/inspect-uuid-domain-controls.py")
info,pair=m["info"],m["pair"]
sha=lambda b:hashlib.sha256(b).digest()
def stamp(d):
    u=bytearray(d[:16]);u[6]=(u[6]&15)|48;u[8]=(u[8]&63)|128
    return bytes(u)
rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
    for size in (196608,229376,245760,262144,278528,491520,524288,1048576):
        for mode in (("default","no-encryption") if lane=="arm64-ios" else ("default",)):
            b=pair([Path(f"inputs/native-large-boundary-{r}")/lane/f"size{size}"/mode/"fixture" for r in (1,2)])
            uid,off,_,_,sig=info(b)
            raw=b[:off]+bytes(16)+b[off+16:sig]
            leaves=[sha(raw[i:i+16384]) for i in range(0,len(raw),16384)]
            candidates={"flat":sha(b"".join(leaves))}
            for group in (8,16,32,64):
                gs=[sha(b"".join(leaves[i:i+group])) for i in range(0,len(leaves),group)]
                candidates[f"group{group}-direct"]=b"".join(gs)
                candidates[f"group{group}-nested"]=sha(b"".join(gs))
                chunks=[sha(raw[i:i+16384*group]) for i in range(0,len(raw),16384*group)]
                candidates[f"raw{group}-nested"]=sha(b"".join(chunks))
            hits=[k for k,v in candidates.items() if stamp(sha(b"/fixture"+v))==uid]
            row={"lane":lane,"size":size,"mode":mode,"bytes":len(raw),"matches":hits}
            rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==32
assert all("flat" in r["matches"] for r in rows if r["bytes"]<262144)
print("Large matches",sum(bool(r["matches"]) for r in rows),"of",len(rows))
Path("report").mkdir(exist_ok=True)
Path("report/large-boundary.json").write_text(json.dumps(rows,indent=2)+"\n")
