"""Inspect import holdout originals without relinking or changing their contents."""
import json,runpy,struct
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
root=Path("inputs")
def symbols(b):
    pos=32
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,size=struct.unpack_from("<II",b,pos)
        if cmd==2:
            sym,n,strings,length=struct.unpack_from("<4I",b,pos+8)
            table=b[strings:strings+length]
            return [dict(name=table[i:table.index(b"\0",i)].decode(errors="replace"),type=hex(t),section=sect,desc=desc,value=value) for i,t,sect,desc,value in (struct.unpack_from("<IBBHQ",b,sym+16*j) for j in range(n))]
        pos+=size
    return []
def imports(b):
    pos=32; result={}
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,size=struct.unpack_from("<II",b,pos)
        if cmd==0x80000022:
            fields=struct.unpack_from("<10I",b,pos+8)
            for i,name in enumerate(("rebase","bind","weakBind","lazyBind","export")):
                off,n=fields[i*2:i*2+2]
                result[name]=b[off:off+n].hex()
        pos+=size
    return result
rows=[]
for source in ("asm","c"):
    objects={}
    for mode in ("native","linux"):
        dirs=[root/f"minimal-macho-{mode}-{r}"/"x86_64"/source for r in (1,2)]
        pair=[m["verified"](d/"main.o",d/"object.sha256") for d in dirs]
        assert pair[0]==pair[1]
        objects[mode]=pair[0]
    for variant in ("executable","executable-no-uuid"):
        outputs={}
        for mode in ("native","linux"):
            dirs=[root/f"minimal-macho-{mode}-{r}"/"x86_64"/source/variant for r in (1,2)]
            assert all((d/"link.exit").read_text().strip()=="0" for d in dirs)
            pair=[m["verified"](d/"imported",d/"SHA256SUMS") for d in dirs]
            assert pair[0]==pair[1]
            outputs[mode]=pair[0]
        a,b=outputs.values()
        diff=m["compare"](a,b)
        row=dict(source=source,variant=variant,objectEqual=objects["native"]==objects["linux"],objectSymbols={k:symbols(v) for k,v in objects.items()},symbols={k:symbols(v) for k,v in outputs.items()},dyldTables={k:imports(v) for k,v in outputs.items()},sizes=diff["sizes"],differences=diff["overlapDifferences"],sections=diff["sectionsChanged"],strictEqual=a==b)
        rows.append(row); print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/import-holdout-inspection.json").write_text(json.dumps(rows,indent=2)+"\n")
