"""Verify real zero-tool metadata and untouched outputs from upstream Dyn."""
import hashlib,json,runpy,struct
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
sha=lambda b:hashlib.sha256(b).hexdigest()
def verified(p,manifest):
    b=p.read_bytes()
    entries={name:digest for digest,name in (l.split() for l in (p.parent/manifest).read_text().splitlines())}
    assert sha(b)==entries[p.name]
    return b
def metadata(b):
    pos=32
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        c,s=struct.unpack_from("<II",b,pos)
        if c==0x32:
            p,m,v,n=struct.unpack_from("<4I",b,pos+8)
            return {"size":s,"platform":p,"minimum":hex(m),"sdk":hex(v),"ntools":n}
        pos+=s
    return None
rows=[];outputs={}
for host in ("linux","macos"):
    bases=[Path(f"inputs/dyn-{host}-{r}") for r in (1,2)]
    assert all(verified(p/"main.o","inputs.sha256")==verified(bases[0]/"main.o","inputs.sha256") for p in bases)
    assert all(verified(p/"public-libSystem.tbd","inputs.sha256")==verified(bases[0]/"public-libSystem.tbd","inputs.sha256") for p in bases)
    for mode in (("public","public-companions","official") if host=="macos" else ("public","public-companions")):
        dirs=[p/mode for p in bases]
        exits=[int((p/"link.exit").read_text()) for p in dirs]
        row={"host":host,"mode":mode,"exits":exits}
        if exits==[0,0]:
            a,b=[verified(p/"handmade-ios","SHA256SUMS") for p in dirs]
            meta=metadata(a)
            row.update(replicasEqual=a==b,metadata=meta,bytes=len(a),sha256=sha(a),signed=u["info"](a)[4]<len(a))
            assert meta=={"size":24,"platform":2,"minimum":"0x110000","sdk":"0x110000","ntools":0}
            outputs[host,mode]=a
        rows.append(row);print(json.dumps(row),flush=True)
for linux_mode in ("public","public-companions"):
    for host,mode in (("macos","public"),("macos","public-companions"),("macos","official")):
        available=("linux",linux_mode) in outputs and (host,mode) in outputs
        print(json.dumps({"comparison":f"linux-{linux_mode} versus {host}-{mode}","equal":outputs["linux",linux_mode]==outputs[host,mode] if available else None}))
Path("report").mkdir(exist_ok=True)
Path("report/dyn-metadata.json").write_text(json.dumps(rows,indent=2)+"\n")
assert len(rows)==5
# Diagnostic experiment: failed links stay visible and do not qualify.
assert all(r.get("replicasEqual") and r.get("signed") for r in rows if r["mode"]!="public")
assert outputs["linux","public-companions"]==outputs["macos","public-companions"]
