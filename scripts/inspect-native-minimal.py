"""Read-only native-only minimal control replay from completed original artifacts."""
import json,runpy,struct
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
root=Path("inputs")
a,b=(root/f"minimal-macho-native-{r}" for r in (1,2))
for name in ("minimal.c","arm64.s","x86_64.s","xcode.txt","linker.txt"):
    assert (a/name).read_bytes()==(b/name).read_bytes(),name
rows=[]
for arch in ("arm64","x86_64"):
    for name in ("profile.txt","sdk-build.txt","compiler.txt"):
        assert (a/arch/name).read_bytes()==(b/arch/name).read_bytes(),name
    for kind in ("asm","c"):
        d,e=(p/arch/kind for p in (a,b))
        obj=[m["verified"](p/"main.o",p/"object.sha256") for p in (d,e)]
        assert obj[0]==obj[1]
        for variant in ("executable","executable-no-uuid","dylib","dylib-no-uuid"):
            x,y=d/variant,e/variant
            exits=[int((p/"link.exit").read_text()) for p in (x,y)]
            assert exits[0]==exits[1]
            row=dict(arch=arch,source=kind,variant=variant,objectBytes=len(obj[0]),exit=exits[0])
            if exits[0]==0:
                outputs=[m["verified"](p/"minimal",p/"SHA256SUMS") for p in (x,y)]
                assert outputs[0]==outputs[1]
                data=outputs[0]
                uid,off,tools,cmds,sig=u["info"](data)
                _,sections,_=m["describe"](data)
                row.update(fileBytes=len(data),textBytes=sections["__TEXT/__text"]["size"],
                    uuidPresent=uid is not None,tools=tools,uuidHypotheses=u["matches"](data,b"minimal"))
                assert (uid is None)==variant.endswith("no-uuid")
            else:
                row["diagnostic"]=(x/"link.log").read_text().strip()
            rows.append(row)
            print(json.dumps(row),flush=True)
assert len(rows)==16
Path("report").mkdir(exist_ok=True)
Path("report/native-minimal-controls.json").write_text(json.dumps(rows,indent=2)+"\n")
