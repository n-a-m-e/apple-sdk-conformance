"""Diagnostic only: original bytes from source-patched writers. No qualification promotion."""
import hashlib,json,runpy
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
m=runpy.run_path("scripts/inspect-fresh-modern-regions.py")
config=json.loads(Path("ci/apple-metadata-compatibility.json").read_text())
rows=[]
for tool in sorted(set(config["families"])-{"mold-macho"}):
    bases=[Path(f"inputs/metadata-compat-{tool}-{r}") for r in (1,2)]
    statuses=[(p/"results/setup-status.txt").read_text().strip() if (p/"results/setup-status.txt").exists() else "missing" for p in bases]
    row={"tool":tool,"classification":"synthetic-tool-identity-diagnostic-only","setup":statuses}
    if statuses!=["ready","ready"]:
        rows.append(row);print(json.dumps(row),flush=True);continue
    a,b=[json.loads((p/"evidence/metadata-compatibility.json").read_text()) for p in bases]
    assert a==b and a["actualLinker"]==tool
    for lane in ("device","simulator"):
        refs=[u["unpack"](Path(f"native/{lane}-{r}/default/payload.tar")) for r in (1,2)]
        assert refs[0]==refs[1]
        for origin in ("native","prepared"):
            ds=[p/"evidence/handmade"/lane/origin/"default" for p in bases]
            exits=[int((p/"link.exit").read_text()) if (p/"link.exit").exists() else None for p in ds]
            result=row|{"lane":lane,"origin":origin,"exits":exits}
            if exits==[0,0]:
                images=[m["verified"](p/"handmade-ios",p/"SHA256SUMS") for p in ds]
                uid,off,tools,cmds,sig=u["info"](images[0])
                diff=m["compare"](refs[0],images[0])
                result.update(replicasEqual=images[0]==images[1],metadataEqual=tools==[(3,"1230.1.0")],actualTools=tools,originalBytesEqual=refs[0]==images[0],sizes=diff["sizes"],overlapDifferences=diff["overlapDifferences"],sha256=hashlib.sha256(images[0]).hexdigest())
            rows.append(result);print(json.dumps(result),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/metadata-compatibility-matrix.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Exact synthetic-identity diagnostic rows",sum(bool(r.get("replicasEqual") and r.get("originalBytesEqual")) for r in rows))
