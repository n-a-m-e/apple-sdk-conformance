"""Compare intact minimal Mach-O outputs and report failure/metadata regions."""
import json,runpy,hashlib
from pathlib import Path
from collections import Counter
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
compare,verified=m["compare"],m["verified"]
root=Path("inputs")
groups={mode:[root/f"minimal-macho-{mode}-{r}" for r in (1,2)] for mode in ("native","linux")}
for name in ("minimal.c","arm64.s","x86_64.s"):
    assert len({(p/name).read_bytes() for pair in groups.values() for p in pair})==1
rows=[]
for arch in ("arm64","x86_64"):
    assert len({(p/arch/"profile.txt").read_bytes() for pair in groups.values() for p in pair})==1
    for kind in ("asm","c"):
        objs={}
        for mode,paths in groups.items():
            dirs=[p/arch/kind for p in paths]
            pair=[verified(d/"main.o",d/"object.sha256") for d in dirs]
            assert pair[0]==pair[1],(mode,arch,kind)
            objs[mode]=pair[0]
        for variant in ("executable","executable-no-uuid","dylib","dylib-no-uuid","dylib-system","dylib-system-no-uuid","relocatable"):
            row=dict(arch=arch,source=kind,variant=variant,objectEqual=objs["native"]==objs["linux"])
            outputs={}
            for mode,paths in groups.items():
                dirs=[p/arch/kind/variant for p in paths]
                exits=[int((d/"link.exit").read_text()) for d in dirs]
                assert exits[0]==exits[1],(arch,kind,variant,mode,exits)
                row[mode+"Exit"]=exits[0]
                if exits[0]==0:
                    pair=[verified(d/"minimal",d/"SHA256SUMS") for d in dirs]
                    assert pair[0]==pair[1],(arch,kind,variant,mode)
                    outputs[mode]=pair[0]
            if len(outputs)==2:
                a,b=outputs["native"],outputs["linux"]
                result=compare(a,b)
                row.update(sizes=result["sizes"],differenceBytes=result["overlapDifferences"],
                    regions=dict(Counter(x["region"] for x in result["differences"])),
                    sectionsChanged=result["sectionsChanged"],strictEqual=a==b)
                if not variant.endswith("no-uuid"):
                    row["nativeUUIDHypotheses"]=u["matches"](a,b"minimal")
            rows.append(row)
            print(json.dumps(row),flush=True)
assert len(rows)==28
Path("report").mkdir(exist_ok=True)
Path("report/minimal-macho.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Original exact matches:",sum(r.get("strictEqual",False) for r in rows),"of",len(rows))
print("Strict comparison is per original fixture; no application qualification implied.")
