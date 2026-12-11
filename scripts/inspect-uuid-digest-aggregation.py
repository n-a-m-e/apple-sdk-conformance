"""Test flat second-level SHA256 over 16 KiB leaves, suggested by native trace.
Original native files only. Trace digests used for verification, never inserted.
"""
import hashlib,json,runpy,itertools
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,info=m["pair"],m["info"]
sha=lambda x:hashlib.sha256(x).digest()
def stamp(d):
    u=bytearray(d[:16]);u[6]=(u[6]&15)|48;u[8]=(u[8]&63)|128
    return bytes(u)
def test(data,salt=b"/fixture",expected=None):
    uid,off,_,_,sig=info(data)
    raw=data[:off]+bytes(16)+data[off+16:sig]
    hits=[];middleHits=[];attempts=0
    for width in (4096,8192,16384,32768,65536,131072,262144):
        leaves=[raw[i:i+width] for i in range(0,len(raw),width)]
        for tail,chunks in (("short",leaves),("padded",[p.ljust(width,b"\0") for p in leaves])):
            hashes=[sha(p) for p in chunks]
            for order,ds in (("forward",hashes),("reverse",hashes[::-1])):
                flat=b"".join(ds)
                for group in (1,2,4,8,16,32,64,len(ds)):
                    for mode,merged in (("aggregate",b"".join(sha(b"".join(ds[i:i+group])) for i in range(0,len(ds),group))),("direct",flat)):
                        if expected and sha(flat).hex()==expected: middleHits.append([width,tail,order])
                        attempts+=1
                        if stamp(sha(salt+merged))==uid:
                            hits.append([width,tail,order,group,mode])
    # A single content region is always a direct leaf for the known small control.
    if stamp(sha(salt+sha(raw)))==uid: hits.append(["whole"])
    return {"bytes":len(raw),"attempts":attempts,"hits":hits,"observedIntermediateMatches":sorted(set(map(tuple,middleHits)))}
rows=[]
root=Path("inputs")
for n in (462,463,464,475):
    paths=[root/f"native-uuid-linkedit-{r}"/"x86_64-ios-simulator"/f"symbols{n}"/"default"/"fixture" for r in (1,2)]
    data=pair(paths)
    expected={463:"6f43236777ea8f291dc57ba07823d34ee43be4d72efbaeb0affbb2d068ef50d9",464:"18ee438569bdd4b81bb7cb235c1990dadce44c4f9abe9783325f7889803dbeee"}.get(n)
    row=test(data,expected=expected);row["symbols"]=n
    rows.append(row);print(json.dumps(row),flush=True)
assert rows[0]["bytes"]==32712 and rows[1]["bytes"]==32768
assert ["whole"] in rows[0]["hits"]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
    for size in (0,4096,8192,12288,16384,20480,28672,32768,49152,65536):
        for mode in (("default","no-encryption") if lane=="arm64-ios" else ("default",)):
            data=pair([root/f"native-uuid-boundary-{r}"/lane/f"size{size}"/mode/"fixture" for r in (1,2)])
            row=test(data);row.update(lane=lane,size=size,mode=mode)
            rows.append(row);print(json.dumps(row),flush=True)
large=[r for r in rows if r["bytes"]>=32768]
print("Large matches",sum(bool(r["hits"]) for r in large),"of",len(large))
Path("report").mkdir(exist_ok=True)
Path("report/uuid-digest-aggregation.json").write_text(json.dumps(rows,indent=2)+"\n")
