"""Inspect import holdout originals without relinking or changing their contents."""
import json,runpy,struct
from collections import Counter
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
            return [dict(name=table[i:table.index(b"\0",i)].decode(errors="replace"),stringOffset=i,type=hex(t),section=sect,desc=desc,value=value) for i,t,sect,desc,value in (struct.unpack_from("<IBBHQ",b,sym+16*j) for j in range(n))]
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
def table_order(b):
    pos=32; result={}
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,size=struct.unpack_from("<II",b,pos)
        if cmd==2:
            sym,n,strings,length=struct.unpack_from("<4I",b,pos+8)
            table=b[strings:strings+length]
            result["stringTableHex"]=table.hex()
            result["stringsInOrder"]=[x.decode(errors="replace") for x in table.split(bytes([0])) if x]
        if cmd==0xb:
            fields=struct.unpack_from("<18I",b,pos+8)
            off,n=fields[12:14]
            result["indirectSymbols"]=list(struct.unpack_from("<"+"I"*n,b,off)) if n else []
        pos+=size
    return result
def layout_ranges(b):
    pos=32; ranges=[(0,32,"mach-header")]
    _,sections,_=m["describe"](b)
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,size=struct.unpack_from("<II",b,pos)
        label=hex(cmd)
        if cmd==0x19:
            label="segment:"+b[pos+8:pos+24].split(bytes([0]),1)[0].decode()
        ranges.append((pos,pos+size,"load:"+label))
        if cmd==0x80000022:
            fields=struct.unpack_from("<10I",b,pos+8)
            for i,name in enumerate(("rebase","bind","weakBind","lazyBind","export")):
                off,n=fields[i*2:i*2+2]
                if n: ranges.append((off,off+n,"linkedit:"+name))
        if cmd==2:
            sym,n,strings,length=struct.unpack_from("<4I",b,pos+8)
            ranges.extend(((sym,sym+16*n,"linkedit:symbols"),(strings,strings+length,"linkedit:strings")))
        if cmd==0xb:
            fields=struct.unpack_from("<18I",b,pos+8)
            off,n=fields[12:14]
            if n: ranges.append((off,off+n*4,"linkedit:indirect-symbols"))
        if cmd in (0x26,0x29,0x80000033,0x80000034):
            off,n=struct.unpack_from("<2I",b,pos+8)
            if n: ranges.append((off,off+n,"linkedit:"+hex(cmd)))
        pos+=size
    for name,sec in sections.items():
        if sec["offset"] and sec["size"]:
            ranges.append((sec["offset"],sec["offset"]+sec["size"],"section:"+name))
    return ranges
def classify(a,b,diff):
    ranges=layout_ranges(a); candidate=layout_ranges(b)
    label=lambda rs,off:next((n for lo,hi,n in rs if lo<=off<hi),"padding-or-unclassified")
    groups={}
    for d in diff["differences"]:
        off=d["offset"]; k=label(ranges,off)
        groups.setdefault(k,[]).append(dict(d,candidateRegion=label(candidate,off)))
    return dict(counts={k:len(v) for k,v in groups.items()},bytes=groups,
        nativeRanges=ranges,linuxRanges=candidate)

def main():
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
            row=dict(source=source,variant=variant,objectEqual=objects["native"]==objects["linux"],objectSymbols={k:symbols(v) for k,v in objects.items()},symbols={k:symbols(v) for k,v in outputs.items()},dyldTables={k:imports(v) for k,v in outputs.items()},sizes=diff["sizes"],differences=diff["overlapDifferences"],sections=diff["sectionsChanged"],strictEqual=a==b,byteRegions=classify(a,b,diff),tableOrder={k:table_order(v) for k,v in outputs.items()})
            rows.append(row)
            print(json.dumps({k:v for k,v in row.items() if k!="byteRegions"}),flush=True)
            print("Byte-region counts",source,variant,json.dumps(row["byteRegions"]["counts"]),flush=True)
            print("Table order",source,variant,json.dumps(row["tableOrder"]),flush=True)
    Path("report").mkdir(exist_ok=True)
    Path("report/import-holdout-inspection.json").write_text(json.dumps(rows,indent=2)+"\n")

if __name__ == '__main__':
    main()
