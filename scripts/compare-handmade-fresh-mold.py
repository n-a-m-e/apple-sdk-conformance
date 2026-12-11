"""Exact fresh object and original unsigned app payload comparison, with separate SDK diagnostic."""
import hashlib,json,runpy,tarfile
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
m=runpy.run_path("scripts/inspect-fresh-modern-regions.py")
sha=lambda b:hashlib.sha256(b).hexdigest()
def read(p,manifest):
    b=p.read_bytes()
    assert sha(b)==(p.parent/manifest).read_text().split()[0],p
    return b
def payload(p):
    b=read(p,"SHA256SUMS")
    with tarfile.open(p) as t:
        assert set(t.getnames())=={"handmade-ios.app","handmade-ios.app/Info.plist","handmade-ios.app/handmade-ios"}
        exe=t.extractfile("handmade-ios.app/handmade-ios").read()
        plist=t.extractfile("handmade-ios.app/Info.plist").read()
    uid,off,tools,commands,sig=u["info"](exe)
    assert tools==[(54321,"0.0.1")] and sig==len(exe)
    assert uid is not None and u["recovered_uuid"](exe)==uid
    return b,exe,plist
roots={h:[Path(f"inputs/fresh-mold-{h}-{r}") for r in (1,2)] for h in ("linux","macos")}
allroots=roots["linux"]+roots["macos"]
for f in ("tool.json","patch.sha256"):
    assert len({(p/f).read_bytes() for p in allroots})==1,f
assert len({json.loads((p/"source.json").read_text())["hash"] for p in allroots})==1
rows=[]
for lane in ("device","simulator"):
    bases={h:[p/"handmade"/lane for p in ps] for h,ps in roots.items()}
    allbases=bases["linux"]+bases["macos"]
    for f in ("source-hash.txt","profile.json"):
        assert len({(p/f).read_bytes() for p in allbases})==1,f
    obj={h:[read(p/"main.o","object.sha256") for p in ps] for h,ps in bases.items()}
    assert all(v[0]==v[1] for v in obj.values())
    for mode in ("default","aligned"):
        dirs=bases["linux"]
        mac=[p/"default" for p in bases["macos"]]
        lin=[p/mode for p in dirs]
        exits=[int((p/"link.exit").read_text()) for p in mac+lin]
        row={"lane":lane,"mode":mode,"freshObjectsEqual":obj["linux"][0]==obj["macos"][0],"exits":exits}
        if exits==[0,0,0,0]:
            a,b,c,d=[payload(p/"payload.tar") for p in mac+lin]
            diff=m["compare"](a[1],c[1])
            row.update(macReplicasEqual=a==b,linuxReplicasEqual=c==d,originalExecutableEqual=a[1]==c[1],plistEqual=a[2]==c[2],originalPayloadEqual=a[0]==c[0],macPayloadSha256=sha(a[0]),linuxPayloadSha256=sha(c[0]),executableOverlapDifferences=diff["overlapDifferences"],sizes=diff["sizes"],sectionsChanged=diff["sectionsChanged"])
        rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/fresh-mold-app.json").write_text(json.dumps(rows,indent=2)+"\n")
assert len(rows)==4
for mode in ("default","aligned"):
    print(mode,"exact complete original payloads",sum(bool(r.get("macReplicasEqual") and r.get("linuxReplicasEqual") and r.get("originalPayloadEqual")) for r in rows if r["mode"]==mode),"of 2")
# Require clean original SDK route equality, separately report aligned diagnostic.
assert all(r.get("macReplicasEqual") and r.get("linuxReplicasEqual") and r.get("originalPayloadEqual") and r.get("freshObjectsEqual") for r in rows if r["mode"]=="default")
