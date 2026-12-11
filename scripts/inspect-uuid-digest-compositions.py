"""Test bounded parallel-digest composition hypotheses around the observed 32 KiB transition."""
import hashlib, struct, json, runpy
from pathlib import Path
from collections import Counter

m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,info=m["pair"],m["info"]
root=Path("inputs")
salt=b"/fixture"
def sha(x): return hashlib.sha256(x).digest()
def uuid_bytes(x):
    b=bytearray(x[:16]); b[6]=(b[6]&15)|48; b[8]=(b[8]&63)|128
    return bytes(b)

def compositions(data):
    uid,off,_,_,sig=info(data)
    raw=data[:off]+bytes(16)+data[off+16:sig]
    hits=[]
    for page in (4096,8192,16384,32768,65536):
        chunks=[raw[i:i+page] for i in range(0,len(raw),page)]
        for tail in ("short","zero-pad"):
            parts=chunks if tail=="short" else [c.ljust(page,b"\0") for c in chunks]
            leaves=[sha(c) for c in parts]
            variants={
                "plain":leaves,
                "reversed":leaves[::-1],
                "truncate16":[x[:16] for x in leaves],
                "hex":[x.hex().encode() for x in leaves],
                "little-endian-words":[b"".join(x[j:j+4][::-1] for j in range(0,32,4)) for x in leaves],
                "salted-leaves":[sha(salt+c) for c in parts],
                "salt-suffix-leaves":[sha(c+salt) for c in parts],
                "leaf-size32":[sha(struct.pack("<I",len(c))+c) for c in parts],
                "leaf-index32":[sha(struct.pack("<I",i)+c) for i,c in enumerate(parts)],
                "leaf-offset64":[sha(struct.pack("<Q",i*page)+c) for i,c in enumerate(parts)],
            }
            for mode,values in variants.items():
                cat=b"".join(values)
                for encoding,body in (("plain",cat),("count32",struct.pack("<I",len(values))+cat),
                    ("count64",struct.pack("<Q",len(values))+cat),
                    ("length64",struct.pack("<Q",len(raw))+cat),
                    ("leaf-lengths",b"".join(struct.pack("<Q",len(c))+v for c,v in zip(chunks,values))),
                    ("nul-separated",b"\0".join(values))):
                    if uuid_bytes(sha(salt+body))==uid:
                        hits.append((page,tail,mode,encoding))
            # Distinguish flat concatenation from binary Merkle composition.
            for odd in ("carry","duplicate"):
                level=leaves[:]
                while len(level)>1:
                    level=[sha(level[i]+level[i+1]) if i+1<len(level) else
                           (level[i] if odd=="carry" else sha(level[i]+level[i]))
                           for i in range(0,len(level),2)]
                if uuid_bytes(sha(salt+level[0]))==uid:
                    hits.append((page,tail,"tree",odd))
    return hits

rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
    for size in (0,4096,8192,12288,16384,20480,28672,32768,49152,65536):
        for mode in (("default","no-encryption") if lane=="arm64-ios" else ("default",)):
            data=pair([root/f"native-uuid-boundary-{r}"/lane/f"size{size}"/mode/"fixture" for r in (1,2)])
            hits=compositions(data)
            rows.append(dict(lane=lane,mode=mode,dataBytes=size,fileBytes=len(data),hits=hits))
            print(lane,mode,size,len(data),"matches",hits)
assert len(rows)==40
assert all(r["hits"] for r in rows if r["fileBytes"]<=24752)
large=[r for r in rows if r["fileBytes"]>=32944]
print("Large observations matched:",sum(bool(r["hits"]) for r in large),"of",len(large))
print("Large hypothesis counts:",Counter(h for r in large for h in r["hits"]))
print("Common hypotheses:",sorted(set.intersection(*(set(r["hits"]) for r in rows))))
Path("report").mkdir(exist_ok=True)
Path("report/uuid-digest-compositions.json").write_text(json.dumps(rows,indent=2)+"\n")
