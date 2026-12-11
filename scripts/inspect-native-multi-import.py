"""Verify native two-import original evidence and inspect actual lazy helper layout."""
import json,runpy,hashlib,os
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
p=runpy.run_path(str(Path(__file__).with_name("inspect-import-holdout.py")))
roots=[Path(f"inputs/native-multi-{r}") for r in (1,2)]
count=int(os.environ.get("IMPORT_COUNT","2"))
assert count in (2,3)
for name in ("multi.c","multi.s","xcode.txt","linker.txt","x86_64/profile.txt","import-count.txt"):
    assert (roots[0]/name).read_bytes()==(roots[1]/name).read_bytes(),name
assert int((roots[0]/"import-count.txt").read_text())==count
required={"_getpid","_getuid"} | ({"_getgid"} if count==3 else set())
rows=[]
for source in ("asm","c"):
    dirs=[r/"x86_64"/source for r in roots]
    objects=[m["verified"](d/"main.o",d/"object.sha256") for d in dirs]
    assert objects[0]==objects[1]
    for variant in ("executable","executable-no-uuid"):
        paths=[d/variant for d in dirs]
        pair=[m["verified"](d/"multi",d/"SHA256SUMS") for d in paths]
        assert pair[0]==pair[1]
        b=pair[0]
        uid,_,_,commands,_=u["info"](b)
        assert not any(c=="0x1d" for c,_ in commands)
        assert bool(uid)!=variant.endswith("no-uuid")
        symbols=p["symbols"](b)
        assert required<={s["name"] for s in symbols}
        _,sections,_=m["describe"](b)
        helper=sections["__TEXT/__stub_helper"]
        row=dict(importCount=count,source=source,variant=variant,size=len(b),sha256=hashlib.sha256(b).hexdigest(),
            helper=helper,helperBytes=b[helper["offset"]:helper["offset"]+helper["size"]].hex(),
            symbols=symbols,dyldTables=p["imports"](b),tableOrder=p["table_order"](b),
            uuidMatches=u["matches"](b,b"multi"))
        rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/native-multi.json").write_text(json.dumps(rows,indent=2)+"\n")
