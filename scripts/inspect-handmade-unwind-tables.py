"""Decode actual compact-unwind tables from verified original outputs, without modifying files."""
import hashlib,json,runpy,struct
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
m=runpy.run_path("scripts/inspect-fresh-modern-regions.py")
def checked(p):
    b=p.read_bytes();assert hashlib.sha256(b).hexdigest()==(p.parent/"SHA256SUMS").read_text().split()[0],p
    return b
def describe(b):
    _,secs,_=m["describe"](b)
    s=secs["__TEXT/__unwind_info"];raw=b[s["offset"]:s["offset"]+s["size"]]
    v,co,cn,po,pn,io,ix=struct.unpack_from("<7I",raw)
    assert v==1
    common=list(struct.unpack_from(f"<{cn}I",raw,co))
    idx=[struct.unpack_from("<III",raw,io+12*i) for i in range(ix)]
    pages=[]
    for base,off,lsda in idx[:-1]:
        kind=struct.unpack_from("<I",raw,off)[0]
        eo,en=struct.unpack_from("<HH",raw,off+4)
        if kind==3:
            lo,ln=struct.unpack_from("<HH",raw,off+8)
            local=list(struct.unpack_from(f"<{ln}I",raw,off+lo))
            enc=common+local
            records=[]
            for i in range(en):
                item=struct.unpack_from("<I",raw,off+eo+4*i)[0]
                records.append([base+(item&0xffffff),hex(enc[item>>24])])
        elif kind==2:
            local=[]
            records=[[addr,hex(enc)] for addr,enc in (struct.unpack_from("<II",raw,off+eo+8*i) for i in range(en))]
        else:raise ValueError(kind)
        pages.append({"kind":kind,"records":records,"localEncodings":[hex(x) for x in local]})
    return {"bytes":len(raw),"hex":raw.hex(),"common":[hex(x) for x in common],"personalityCount":pn,"firstLevel":idx,"pages":pages}
def main():
    rows=[]
    for lane in ("device","simulator"):
        refs=[u["unpack"](Path(f"native/{lane}-{r}/default/payload.tar")) for r in (1,2)]
        assert refs[0]==refs[1]
        for origin in ("native","prepared"):
            blobs=[checked(Path(f"inputs/handmade-mold-{r}/handmade/{lane}/{origin}/default/handmade-ios")) for r in (1,2)]
            assert blobs[0]==blobs[1]
            row={"lane":lane,"origin":origin,"native":describe(refs[0]),"candidate":describe(blobs[0])}
            rows.append(row);print(json.dumps(row),flush=True)
    Path("report").mkdir(exist_ok=True)
    Path("report/handmade-unwind-tables.json").write_text(json.dumps(rows,indent=2)+"\n")

if __name__ == '__main__': main()
