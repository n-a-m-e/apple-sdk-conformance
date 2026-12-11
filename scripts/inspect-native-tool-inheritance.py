"""Verify independent native intermediate and final images; report genuine tool propagation."""
import hashlib,json,runpy
from pathlib import Path
metadata=runpy.run_path("scripts/macho-build-metadata.py")["build_metadata"]
def read(p,manifest):
    b=p.read_bytes()
    assert hashlib.sha256(b).hexdigest()==(p.parent/manifest).read_text().split()[0],p
    return b
rows=[]
for lane in ("device","simulator"):
    roots=[Path(f"inputs/native-tool-inheritance-{r}/{lane}") for r in (1,2)]
    assert read(roots[0]/"main.o","object.sha256")==read(roots[1]/"main.o","object.sha256")
    for mode in ("direct","modern-partial","classic-partial","classic-legacy-partial"):
        ds=[p/mode for p in roots]
        exits=[int((p/"partial.exit").read_text()) for p in ds]
        for final in ("modern","classic"):
            row={"lane":lane,"intermediate":mode,"final":final,"partialExits":exits}
            if exits==[0,0]:
                a,b=[read(p/"input.o","inputs.sha256") for p in ds]
                row.update(inputEqual=a==b,inputMetadata=metadata(a))
                fs=[p/final for p in ds]
                links=[int((p/"link.exit").read_text()) for p in fs]
                row["linkExits"]=links
                if links==[0,0]:
                    c,d=[read(p/"handmade-ios","SHA256SUMS") for p in fs]
                    row.update(finalEqual=c==d,outputMetadata=metadata(c),bytes=len(c),sha256=hashlib.sha256(c).hexdigest())
                    row["inheritedTools"]=[t for r in metadata(a) for t in r["tools"] if any(t in x["tools"] for x in metadata(c))]
            rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/native-tool-inheritance.json").write_text(json.dumps(rows,indent=2)+"\n")
assert len(rows)==16
assert all(r.get("inputEqual") and r.get("finalEqual") for r in rows if r["intermediate"]=="direct")
