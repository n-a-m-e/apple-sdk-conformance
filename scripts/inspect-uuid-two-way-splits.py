"""Exhaustively test two-piece SHA256 composition on small and first failing native fixtures.
Read-only: no executable is generated, changed, or reused as a Linux build input.
"""
import hashlib, json, runpy
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,info=m["pair"],m["info"]
root=Path("inputs")
def sha(b): return hashlib.sha256(b).digest()
def stamp(d):
    b=bytearray(d[:16]); b[6]=(b[6]&15)|48; b[8]=(b[8]&63)|128
    return bytes(b)

def test(data):
    expected,offset,_,_,sig=info(data)
    raw=data[:offset]+bytes(16)+data[offset+16:sig]
    hits=[]
    # The one-piece positive control is separately retained.
    whole=stamp(sha(b"/fixture"+sha(raw)))==expected
    # Every byte boundary, including unaligned and zero-length endpoints.
    # Fixed and proportional chunk boundaries are both subsets of this test.
    left=hashlib.sha256()
    for split in range(len(raw)+1):
        a=left.digest()
        b=sha(raw[split:])
        for mode,body in (
            ("forward",a+b),("reverse",b+a),
            ("first-raw",raw[:split]+b),("last-raw",a+raw[split:]),
            ("tree",sha(a+b)),
        ):
            if stamp(sha(b"/fixture"+body))==expected:
                hits.append((split,mode))
        if split<len(raw): left.update(raw[split:split+1])
    return dict(bytes=len(data),hashDomainBytes=len(raw),whole=whole,splits=hits)

rows=[]
for lane,mode,size in (
    ("x86_64-ios-simulator","default",20480),
    ("x86_64-ios-simulator","default",28672),
    ("arm64-ios-simulator","default",16384),
    ("arm64-ios","default",0),
    ("arm64-ios","no-encryption",16384),
):
    data=pair([root/f"native-uuid-boundary-{r}"/lane/f"size{size}"/mode/"fixture" for r in (1,2)])
    row=test(data)
    row.update(lane=lane,mode=mode,dataBytes=size)
    rows.append(row)
    print(lane,mode,size,row,flush=True)
assert rows[0]["whole"],"known positive control lost"
assert len(rows)==5
print("Failing original observations with any split match:",sum(bool(r["splits"]) for r in rows[1:]),"of",len(rows)-1)
Path("report").mkdir(exist_ok=True)
Path("report/uuid-two-way-splits.json").write_text(json.dumps(rows,indent=2)+"\n")
