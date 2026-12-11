"""Bounded exhaustive uniform chunk widths at the observed 32 KiB transition.
Compare only hashes computed in memory from verified original native files.
The earlier arbitrary two-way split test did not cover three or more chunks.
"""
import hashlib,json,runpy
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,info=m["pair"],m["info"]
root=Path("inputs")
salt=b"/fixture"
def sha(data): return hashlib.sha256(data).digest()
def uuid_bytes(d):
    b=bytearray(d[:16]); b[6]=(b[6]&15)|48; b[8]=(b[8]&63)|128
    return bytes(b)
def check(data):
    uid,off,_,_,sig=info(data)
    raw=data[:off]+bytes(16)+data[off+16:sig]
    hits=[]; attempts=0
    for width in range(1,len(raw)+1):
        parts=[raw[i:i+width] for i in range(0,len(raw),width)]
        leaves=[sha(p) for p in parts]
        cat=b"".join(leaves)
        for mode,body in (
            ("prefix",salt+cat),("suffix",cat+salt),
            ("reverse",salt+b"".join(reversed(leaves))),
            ("interleaved",salt+b"".join(leaves[::2]+leaves[1::2])),
            ("salt-first-leaf",salt+sha(salt+parts[0])+b"".join(leaves[1:])),
            ("per-leaf-prefix",salt+b"".join(sha(salt+p) for p in parts)),
            ("per-leaf-suffix",salt+b"".join(sha(p+salt) for p in parts)),
        ):
            attempts+=1
            if uuid_bytes(sha(body))==uid:
                hits.append((width,len(parts),mode))
    return dict(fileBytes=len(data),attempts=attempts,hits=hits)
rows=[]
for count in (462,463,464):
    paths=[root/f"native-uuid-linkedit-{r}"/"x86_64-ios-simulator"/f"symbols{count}"/"default"/"fixture" for r in (1,2)]
    row=check(pair(paths)); row["symbols"]=count
    rows.append(row); print(json.dumps(row),flush=True)
assert rows[0]["fileBytes"]==32712 and rows[1]["fileBytes"]==32768
assert (32712,1,"prefix") in map(tuple,rows[0]["hits"])
Path("report").mkdir(exist_ok=True)
Path("report/uuid-uniform-widths.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Evaluations",sum(r["attempts"] for r in rows),"failing-size samples with hits",sum(bool(r["hits"]) for r in rows[1:]))
