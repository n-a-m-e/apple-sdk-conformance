"""Read-only focused analysis of original Mold minimal files and failures."""
import hashlib,json,struct,runpy
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
root=Path("inputs")
rows=[]
def command_ranges(b):
    pos=32
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,n=struct.unpack_from("<II",b,pos)
        assert n>=8 and pos+n<=len(b)
        label=hex(cmd)
        if cmd==0x19:
            label+=":"+b[pos+8:pos+24].split(bytes([0]),1)[0].decode()
        yield pos,pos+n,label
        pos+=n
for tool in ("mold-rust","mold-macho"):
    for profile,arch in (("modern","arm64"),("modern","x86_64"),("macos","x86_64"),("imported","x86_64")):
        leaf="imported" if profile=="imported" else "minimal"
        for source in ("asm","c"):
            for variant in ("executable","executable-no-uuid"):
                paths=[root/f"non-llvm-{tool}-{r}"/profile/arch/source/variant for r in (1,2)]
                refs=[Path("native")/profile/str(r)/arch/source/variant for r in (1,2)]
                exits=[int((p/"link.exit").read_text()) for p in paths]
                row=dict(tool=tool,profile=profile,arch=arch,source=source,variant=variant,exits=exits)
                if exits==[0,0]:
                    a,c=[m["verified"](p/leaf,p/"SHA256SUMS") for p in refs]
                    b,d=[m["verified"](p/leaf,p/"SHA256SUMS") for p in paths]
                    assert a==c and b==d
                    dif=m["compare"](a,b)
                    cmds=list(command_ranges(a))
                    row.update(sizes=dif["sizes"],buildTools={"native":u["info"](a)[2],"mold":u["info"](b)[2]},sections=dif["sectionsChanged"],
                        nonUuidBytes=[dict(x,command=next(({"name":n,"offset":x["offset"]-lo} for lo,hi,n in cmds if lo<=x["offset"]<hi),None)) for x in dif["differences"] if x["region"]!="LC_UUID"],
                        nativeSHA256=hashlib.sha256(a).hexdigest(),moldSHA256=hashlib.sha256(b).hexdigest())
                else:
                    assert exits[0]==exits[1]
                    logs=[(p/"link.log").read_text(errors="replace").splitlines() for p in paths]
                    row["errors"]=[[line for line in log if "error" in line.lower() or "undefined" in line.lower()][-10:] for log in logs]
                rows.append(row)
                if tool=="mold-macho": print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/mold-minimal-fields.json").write_text(json.dumps(rows,indent=2)+"\n")
