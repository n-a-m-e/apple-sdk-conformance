"""Strict, unmodified relink comparison against the appropriate distinct reference."""
import hashlib,json,runpy
from pathlib import Path
m=runpy.run_path("scripts/inspect-fresh-modern-regions.py")
u=runpy.run_path("scripts/handmade-mold-uuid.py")
def read(p,manifest="SHA256SUMS"):
    b=p.read_bytes()
    entries={name:digest for digest,name in (line.split() for line in (p.parent/manifest).read_text().splitlines())}
    assert hashlib.sha256(b).hexdigest()==entries[p.name],p
    return b
rows=[]
for route in ("shared-mold","classic"):
    for lane in ("device","simulator"):
        bases=[Path(f"inputs/metadata-{route}-{r}/handmade/{lane}") for r in (1,2)]
        objects=[read(p/"main.o","object.sha256") for p in bases]
        assert objects[0]==objects[1]
        modes=("default","no-uuid") if route=="shared-mold" else ("default","legacy-env","legacy-env-original-stub")
        for mode in modes:
            ds=[p/mode for p in bases]
            exits=[int((p/"link.exit").read_text()) for p in ds]
            row={"route":route,"lane":lane,"mode":mode,"exits":exits}
            if route=="shared-mold":
                refs=[Path(f"reference/mold-{r}/handmade/{lane}/prepared/{mode}/handmade-ios") for r in (1,2)]
                for r in (1,2):
                    mac=Path(f"inputs/metadata-shared-mold-{r}")
                    linux=Path(f"reference/mold-{r}")
                    assert json.loads((mac/"tool.json").read_text())==json.loads((linux/"tool.json").read_text())
                    assert (mac/"patch.sha256").read_text()==(linux/"patch.sha256").read_text()
            else:
                refmode="classic" if mode=="default" else "classic-legacy-env"
                refs=[Path(f"reference/native-{r}/{lane}/{refmode}/handmade-ios") for r in (1,2)]
            a,b=[read(p) for p in refs]
            assert a==b
            if exits==[0,0]:
                c,d=[read(p/"handmade-ios") for p in ds]
                diff=m["compare"](a,c)
                row.update(replicasEqual=c==d,strictEqual=a==c,sizes=diff["sizes"],overlapDifferences=diff["overlapDifferences"],sectionsChanged=diff["sectionsChanged"],candidateTools=u["info"](c)[2],referenceTools=u["info"](a)[2],sha256=hashlib.sha256(c).hexdigest())
            rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==10
Path("report").mkdir(exist_ok=True)
Path("report/metadata-route-comparison.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Exact shared-linker relinks",sum(bool(r.get("replicasEqual") and r.get("strictEqual")) for r in rows if r["route"]=="shared-mold"),"of 4")
print("Exact classic relinks",sum(bool(r.get("replicasEqual") and r.get("strictEqual")) for r in rows if r["route"]=="classic"),"of 6")
