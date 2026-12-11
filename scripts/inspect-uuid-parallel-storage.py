"""Read-only test of fixed-slot parallel SHA256 digest layouts.
Hypotheses, not a claim about Apple's private linker implementation.
"""
import hashlib,itertools,json,runpy,struct
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,info=m["pair"],m["info"]
sha=lambda b: hashlib.sha256(b).digest()
def stamp(h):
    u=bytearray(h[:16]); u[6]=(u[6]&15)|48; u[8]=(u[8]&63)|128
    return bytes(u)
def hypotheses(data):
    uid,off,_,_,sig=info(data)
    raw=data[:off]+bytes(16)+data[off+16:sig]
    salt=b"/fixture"
    hits=set(); attempts=0
    def check(label,payload):
        nonlocal attempts
        attempts+=1
        if stamp(sha(salt+payload))==uid: hits.add(label)
    check("small-control",sha(raw))
    for width in (4096,8192,16384,32768,65536,131072):
        chunks=[raw[i:i+width] for i in range(0,len(raw),width)]
        for tail,parts in (("short",chunks),("pad", [x.ljust(width,b"\0") for x in chunks]),("drop",chunks[:-1]),("empty-extra",chunks+[b""]),("zero-extra",chunks+[bytes(width)])):
            if not parts: continue
            leaves=[sha(p) for p in parts]
            for size in (16,20,28,32):
                for stride in sorted({size,32,40,48,64,128}):
                    if stride<size: continue
                    for offset in sorted({0,stride-size,(stride-size)//2}):
                        slots=[bytes(offset)+v[:size]+bytes(stride-size-offset) for v in leaves]
                        for reserve in sorted({len(slots),2,4,8,16,32,64,1<<(len(slots)-1).bit_length()}):
                            if reserve<len(slots): continue
                            for padding in ("zero","empty-digest"):
                                fill=bytes(stride) if padding=="zero" else bytes(offset)+sha(b"")[:size]+bytes(stride-size-offset)
                                body=b"".join(slots+[fill]*(reserve-len(slots)))
                                check(f"{width}/{tail}/{size}/{stride}/{offset}/{reserve}/{padding}",body)
            # Common alternate reductions of independent worker digests.
            xor=bytes(a^b for a,b in zip(leaves[0],leaves[-1])) if len(leaves)==2 else None
            if xor is not None: check(f"{width}/{tail}/xor",xor)
            for repeat in (1,2,4):
                check(f"{width}/{tail}/repeat{repeat}",b"".join(v*repeat for v in leaves))
            for end in ("<",">"):
                check(f"{width}/{tail}/offsets-{end}",b"".join(struct.pack(end+"QQ",i*width,len(p))+v for i,(p,v) in enumerate(zip(parts,leaves))))
    return {"bytes":len(data),"attempts":attempts,"hits":sorted(hits)}
root=Path("inputs")
rows=[]
for n in (462,463,464,475):
    data=pair([root/f"native-uuid-linkedit-{r}"/"x86_64-ios-simulator"/f"symbols{n}"/"default"/"fixture" for r in (1,2)])
    row=hypotheses(data); row["symbols"]=n; rows.append(row); print(json.dumps(row),flush=True)
assert rows[0]["bytes"]==32712 and rows[1]["bytes"]==32768
assert "small-control" in rows[0]["hits"]
print("Large fixture hits",sum(bool(r["hits"]) for r in rows[1:]),"of",len(rows)-1)
Path("report").mkdir(exist_ok=True)
Path("report/parallel-storage.json").write_text(json.dumps(rows,indent=2)+"\n")
