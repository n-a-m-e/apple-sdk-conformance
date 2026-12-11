"""Original Handmade C executable comparison, with independent linker-only provenance."""
import hashlib,json,runpy,os
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
m=runpy.run_path("scripts/inspect-fresh-modern-regions.py")
sha=lambda b:hashlib.sha256(b).hexdigest()
def verified(p,manifest="SHA256SUMS"):
    b=p.read_bytes()
    entries={name:digest for digest,name in (line.split() for line in (p.parent/manifest).read_text().splitlines())}
    assert sha(b)==entries[p.name],p
    return b
compat=os.environ.get("APPLE_METADATA_COMPAT")=="1"
if compat:
    records=[json.loads(Path(f"inputs/handmade-mold-{r}/metadata-compatibility.json").read_text()) for r in (1,2)]
    assert records[0]==records[1] and records[0]["actualLinker"]=="mold-completeuuid"
    assert records[0]["classification"]=="synthetic-tool-identity-diagnostic-only"
rows=[]
for lane in ("device","simulator"):
    refs=[u["unpack"](Path(f"native/{lane}-{r}/default/payload.tar")) for r in (1,2)]
    assert refs[0]==refs[1]
    dirs=[Path(f"inputs/handmade-mold-{r}/handmade/{lane}") for r in (1,2)]
    for r,p in enumerate(dirs,1):
        assert verified(p/"native.o","inputs.sha256")==verified(Path(f"native/{lane}-{r}/main.o"),"object.sha256")
        for name in ("prepared.o","original.tbd","prepared-provenance.json"):
            verified(p/name,"inputs.sha256")
        for line in (p/"inputs.sha256").read_text().splitlines():
            digest,name=line.split()
            assert sha((p/name).read_bytes())==digest
    assert all((dirs[0]/f).read_bytes()==(dirs[1]/f).read_bytes() for f in ("inputs.sha256","sysroot.hash"))
    for origin in ("native","prepared"):
        for mode in ("default","no-uuid"):
            ds=[d/origin/mode for d in dirs]
            exits=[int((d/"link.exit").read_text()) for d in ds]
            row={"lane":lane,"origin":origin,"mode":mode,"exits":exits,"classification":"synthetic-tool-identity-diagnostic-only" if compat else "genuine-tool-identity"}
            if exits==[0,0]:
                a,b=[verified(p/"handmade-ios") for p in ds]
                uid,off,tools,commands,sig=u["info"](a)
                assert sig==len(a) and tools==([(3,"1230.1.0")] if compat else [(54321,"0.0.1")])
                row.update(replicasEqual=a==b,sha256=sha(a),uuidVerified=(uid is not None and u["recovered_uuid"](a)==uid if mode=="default" else uid is None))
                diff=m["compare"](refs[0],a)
                row.update(sizes=diff["sizes"],overlapDifferences=diff["overlapDifferences"],sectionsChanged=diff["sectionsChanged"],strictEqual=a==refs[0])
                counts={}
                for d in diff["differences"]:counts[d["region"]]=counts.get(d["region"],0)+1
                row["differenceRegions"]=counts
            rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/handmade-mold-content-uuid.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Reproducible UUID-valid original Handmade C relinks",sum(bool(r.get("replicasEqual") and r.get("uuidVerified")) for r in rows),"of",len(rows))
assert len(rows)==8 and all(r.get("replicasEqual") and r.get("uuidVerified") for r in rows)

if compat:
    print("Synthetic metadata exact original executable matches",sum(bool(r.get("strictEqual")) for r in rows if r["mode"]=="default"),"of 4")
    assert all(r.get("strictEqual") for r in rows if r["mode"]=="default")
