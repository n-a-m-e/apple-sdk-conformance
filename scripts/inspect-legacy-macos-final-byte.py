"""Locate the remaining legacy macOS byte in intact original reproducible outputs."""
import runpy,struct,json,hashlib
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
root=Path("inputs")
rows=[]
for source in ("asm","c"):
    for variant in ("executable","executable-no-uuid"):
        data={}
        for mode in ("native","linux"):
            dirs=[root/f"minimal-macho-{mode}-{r}"/"x86_64"/source/variant for r in (1,2)]
            pair=[m["verified"](d/"minimal",d/"SHA256SUMS") for d in dirs]
            assert pair[0]==pair[1]
            data[mode]=pair[0]
        a,b=data["native"],data["linux"]
        result=m["compare"](a,b)
        ranges=[]
        pos=32
        for _ in range(struct.unpack_from("<I",a,16)[0]):
            cmd,size=struct.unpack_from("<II",a,pos)
            ranges.append((pos,pos+size,hex(cmd)))
            pos+=size
        differences=[]
        for d in result["differences"]:
            offset=d["offset"]
            if d["region"]=="LC_UUID": continue
            command=next(((start,cmd) for start,end,cmd in ranges if start<=offset<end),None)
            differences.append(dict(d,command=command,relativeOffset=offset-command[0] if command else None,
                nativeContext=a[max(0,offset-8):offset+9].hex(),linuxContext=b[max(0,offset-8):offset+9].hex()))
        row=dict(source=source,variant=variant,differences=differences,hashes={k:hashlib.sha256(v).hexdigest() for k,v in data.items()})
        assert len(differences)==1,row
        rows.append(row)
        print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/legacy-macos-final-byte.json").write_text(json.dumps(rows,indent=2)+"\n")
