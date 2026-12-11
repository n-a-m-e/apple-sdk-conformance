"""Read-only minimal metadata matrix: independent assembly, original output and load commands."""
import hashlib,json,runpy,struct
from pathlib import Path
metadata=runpy.run_path("scripts/macho-build-metadata.py")["build_metadata"]
m=runpy.run_path("scripts/inspect-fresh-modern-regions.py")
u=runpy.run_path("scripts/handmade-mold-uuid.py")
modes=("executable","executable-no-uuid","executable-reproducible","executable-legacy-env","executable-nolib","executable-sdk-zero","dylib","dylib-system","bundle","bundle-system","relocatable","static","static-version","preload","classic-executable","classic-legacy-executable")
def read(p,manifest):
    b=p.read_bytes()
    assert hashlib.sha256(b).hexdigest()==(p.parent/manifest).read_text().split()[0],p
    return b
rows=[]
for profile in ("modern","legacy"):
    for arch in ("arm64","x86_64"):
        roots=[Path(f"inputs/minimal-metadata-{r}/{profile}/{arch}/asm") for r in (1,2)]
        obj=[read(p/"main.o","object.sha256") for p in roots]
        assert obj[0]==obj[1]
        for mode in modes:
            ds=[p/mode for p in roots]
            exits=[int((p/"link.exit").read_text()) for p in ds]
            row={"profile":profile,"arch":arch,"mode":mode,"exits":exits,"objectMetadata":metadata(obj[0]),"diagnostics":[(p/"link.log").read_text()[:600] for p in ds]}
            if exits==[0,0]:
                a,b=[read(p/"minimal","SHA256SUMS") for p in ds]
                _,sections,_=m["describe"](a)
                uid,off,tools,cmds,sig=u["info"](a)
                out=metadata(a)
                row.update(replicasEqual=a==b,bytes=len(a),textBytes=sections.get("__TEXT/__text",{}).get("size"),filetype=struct.unpack_from("<I",a,12)[0],metadata=out,uuidPresent=uid is not None,signed=sig<len(a),sha256=hashlib.sha256(a).hexdigest())
                row["toolFreeModernCommand"]=any(x["command"]=="LC_BUILD_VERSION" and x["ntools"]==0 for x in out)
                row["toolFreeDynamicExecutable"]=row["filetype"]==2 and row["toolFreeModernCommand"] and any(struct.unpack_from("<I",a,offset)[0]==0xe for offset in m["describe"](a)[0] if isinstance(offset,int))
            rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/minimal-metadata.json").write_text(json.dumps(rows,indent=2)+"\n")
assert len(rows)==64
assert all(r.get("replicasEqual") for r in rows if r["profile"]=="modern" and r["mode"]=="executable")
print("Successful independently equal configurations",sum(bool(r.get("replicasEqual")) for r in rows),"of",len(rows))
print("Tool-free modern build-version commands",[(r["profile"],r["arch"],r["mode"],r["filetype"]) for r in rows if r.get("toolFreeModernCommand") and r.get("replicasEqual")])
print("Tool-free dynamic executable controls",[(r["profile"],r["arch"],r["mode"]) for r in rows if r.get("toolFreeDynamicExecutable") and r.get("replicasEqual")])
