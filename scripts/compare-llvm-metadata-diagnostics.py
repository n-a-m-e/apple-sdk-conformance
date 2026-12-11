"""Strict original LLVM relink comparisons; synthetic metadata never qualifies official builds."""
import hashlib,json,runpy
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
m=runpy.run_path("scripts/inspect-fresh-modern-regions.py")
sha=lambda b:hashlib.sha256(b).hexdigest()
rows=[]
for version in map(str,range(17,24)):
    bases=[Path(f"inputs/llvm-metadata-{version}-{r}") for r in (1,2)]
    if all((p/"tool.json").is_file() for p in bases):
        assert (bases[0]/"tool.json").read_bytes()==(bases[1]/"tool.json").read_bytes()
        assert json.loads((bases[0]/"tool.json").read_text())["appleMetadataDiagnostic"]
    packages=all((p/"linker.sha256").is_file() for p in bases)
    if packages:
        for name in ("linker.sha256","patch.sha256","store-path.txt","commit.txt","run.txt"):
            assert (bases[0]/name).read_bytes()==(bases[1]/name).read_bytes(),name
    for lane in ("device","simulator"):
        refs=[u["unpack"](Path(f"native/{lane}-{r}/default/payload.tar")) for r in (1,2)]
        assert refs[0]==refs[1]
        for origin in ("native","prepared"):
            for mode in ("default","metadata-only","no-uuid"):
                ds=[p/"handmade"/lane/origin/mode for p in bases]
                exits=[int((p/"link.exit").read_text()) if (p/"link.exit").is_file() else None for p in ds]
                row={"llvm":version,"lane":lane,"origin":origin,"mode":mode,"exits":exits,"sharedPackageVerified":packages,"classification":"synthetic-tool-identity-diagnostic-only"}
                if exits==[0,0]:
                    assert packages
                    assert (bases[0]/"handmade"/lane/"inputs.sha256").read_bytes()==(bases[1]/"handmade"/lane/"inputs.sha256").read_bytes()
                    for r,p in enumerate(bases,1):
                        d=p/"handmade"/lane
                        for line in (d/"inputs.sha256").read_text().splitlines():
                            digest,name=line.split()
                            assert sha((d/name).read_bytes())==digest
                        assert (d/"native.o").read_bytes()==m["verified"](Path(f"native/{lane}-{r}/main.o"),Path(f"native/{lane}-{r}/object.sha256"))
                    a,b=[m["verified"](p/"handmade-ios",p/"SHA256SUMS") for p in ds]
                    uid,off,tools,cmds,sig=u["info"](a)
                    assert tools==[(3,"1230.1.0")] and sig==len(a)
                    diff=m["compare"](refs[0],a)
                    row.update(replicasEqual=a==b,strictEqual=a==refs[0],metadataEqual=True,uuidVerified=uid is not None and u["recovered_uuid"](a)==uid if mode=="default" else uid is None if mode=="no-uuid" else None,sha256=sha(a),sizes=diff["sizes"],overlapDifferences=diff["overlapDifferences"],sectionsChanged=diff["sectionsChanged"])
                rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/llvm-metadata-diagnostics.json").write_text(json.dumps(rows,indent=2)+"\n")
assert len(rows)==84
for version in map(str,range(17,24)):
    group=[r for r in rows if r["llvm"]==version and r["mode"]=="default"]
    print("LLVM",version,"exact diagnostic rows",sum(bool(r.get("replicasEqual") and r.get("strictEqual") and r.get("uuidVerified")) for r in group),"of",len(group))
