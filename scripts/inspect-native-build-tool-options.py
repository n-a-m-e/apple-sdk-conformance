"""Compare untouched native outputs and classify actual metadata, not accepted flags alone."""
import hashlib,json,runpy,struct,tarfile
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
def read(p,manifest):
    b=p.read_bytes();assert hashlib.sha256(b).hexdigest()==(p.parent/manifest).read_text().split()[0],p
    return b
def metadata(b):
    pos=32; rows=[]
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,size=struct.unpack_from("<II",b,pos)
        if cmd==0x32:
            p,minos,sdk,n=struct.unpack_from("<4I",b,pos+8)
            rows.append({"command":"LC_BUILD_VERSION","platform":p,"minos":hex(minos),"sdk":hex(sdk),"ntools":n,"tools":[list(struct.unpack_from("<II",b,pos+24+8*i)) for i in range(n)]})
        elif cmd in (0x24,0x25,0x2f,0x30):
            minos,sdk=struct.unpack_from("<II",b,pos+8)
            rows.append({"command":hex(cmd),"minos":hex(minos),"sdk":hex(sdk)})
        pos+=size
    return rows
modes=("default","modern","reproducible","no-version-command","force-version-command","legacy-env","no-tool-version","no-tool-versions","no-build-tool-version","no-build-version-tool","no-build-version-tools","no-build-version","no-linker-version","no-linker-id","sdk-zero","classic","classic-legacy-env")
rows=[]
for lane in ("device","simulator"):
    bases=[Path(f"inputs/native-build-tool-{r}/{lane}") for r in (1,2)]
    original=[]
    for p in bases:
        read(p/"original.tar","original.sha256")
        with tarfile.open(p/"original.tar") as t: original.append(t.extractfile("handmade-ios.app/handmade-ios").read())
    assert original[0]==original[1]
    for mode in modes:
        ds=[p/mode for p in bases]
        exits=[int((p/"link.exit").read_text()) for p in ds]
        row={"lane":lane,"mode":mode,"exits":exits,"diagnostics":[(p/"link.log").read_text()[:600] for p in ds]}
        if exits==[0,0]:
            a,b=[read(p/"handmade-ios","SHA256SUMS") for p in ds]
            row.update(replicasEqual=a==b,originalEqual=a==original[0],metadata=metadata(a),uuidPresent=u["info"](a)[0] is not None,bytes=len(a))
            row["samePlatformVersionsWithoutTool"]=any(x.get("command")=="LC_BUILD_VERSION" and x.get("ntools")==0 and any(all(x[k]==y.get(k) for k in ("platform","minos","sdk")) for y in metadata(original[0])) for x in row["metadata"])
        rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==34
assert all(r.get("replicasEqual") and r.get("metadata") for r in rows if r["mode"]=="default")
Path("report").mkdir(exist_ok=True)
Path("report/native-build-tool-options.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Same platform/version, no tool entries",[(r["lane"],r["mode"]) for r in rows if r.get("samePlatformVersionsWithoutTool")])
