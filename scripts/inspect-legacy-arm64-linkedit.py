"""Read-only ARM64 legacy linkedit structure comparison for original paired outputs."""
import json,runpy,struct,hashlib
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
root=Path("inputs")
def parse(b):
    n,size=struct.unpack_from("<II",b,16)
    commands={}; regions={}
    pos=32
    for _ in range(n):
        cmd,length=struct.unpack_from("<II",b,pos)
        assert length>=8 and pos+length<=32+size
        if cmd==0x19:
            name,va,vs,off,fs=struct.unpack_from("<16s4Q",b,pos+8)
            label=name.rstrip(b"\0").decode()
            commands["segment:"+label]=dict(vmaddr=va,vmsize=vs,offset=off,size=fs)
        elif cmd==0x80000022:
            values=struct.unpack_from("<10I",b,pos+8)
            for i,name in enumerate(("rebase","bind","weakBind","lazyBind","export")):
                regions[name]=values[2*i:2*i+2]
        elif cmd==2:
            sym,nsyms,stroff,strsize=struct.unpack_from("<4I",b,pos+8)
            regions["symbols"]=(sym,nsyms*16); regions["strings"]=(stroff,strsize)
        elif cmd in (0x26,0x29):
            regions[{0x26:"functionStarts",0x29:"dataInCode"}[cmd]]=struct.unpack_from("<2I",b,pos+8)
        elif cmd==0xb:
            commands["dysymtab"]=struct.unpack_from("<18I",b,pos+8)
        elif cmd==0x2c:
            commands["encryption"]=struct.unpack_from("<4I",b,pos+8)
        pos+=length
    contents={}
    for name,(off,length) in regions.items():
        assert off+length<=len(b)
        contents[name]=dict(offset=off,size=length,hex=b[off:off+length].hex())
    return dict(length=len(b),commands=commands,regions=contents)
rows=[]
for source in ("asm","c"):
    data={}
    for side in ("native","linux"):
        dirs=[root/f"minimal-macho-{side}-{r}"/"arm64"/source/"executable-no-uuid" for r in (1,2)]
        originals=[m["verified"](d/"minimal",d/"SHA256SUMS") for d in dirs]
        assert originals[0]==originals[1]
        data[side]=parse(originals[0])
    a,b=data["native"],data["linux"]
    changes={k:dict(native=a["regions"].get(k),linux=b["regions"].get(k)) for k in sorted(a["regions"].keys()|b["regions"].keys()) if a["regions"].get(k)!=b["regions"].get(k)}
    row=dict(source=source,nativeBytes=a["length"],linuxBytes=b["length"],nativeCommands=a["commands"],linuxCommands=b["commands"],changedLinkedit=changes)
    rows.append(row)
    print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/legacy-arm64-linkedit.json").write_text(json.dumps(rows,indent=2)+"\n")
