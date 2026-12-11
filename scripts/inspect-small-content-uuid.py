"""Check small-file UUID predictions and provenance using intact original pairs."""
import hashlib, json, runpy
from pathlib import Path
from collections import Counter
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
root=Path("inputs")
def read_pair(mode,arch,kind,variant):
    paths=[root/f"minimal-macho-{mode}-{r}"/arch/kind/variant for r in (1,2)]
    data=[m["verified"](p/"minimal",p/"SHA256SUMS") for p in paths]
    assert data[0]==data[1]
    return data[0]
def predicted(data):
    uid,off,tools,_,sig=u["info"](data)
    assert uid is not None and sig==len(data) and len(data)<32768
    raw=data[:off]+bytes(16)+data[off+16:]
    digest=bytearray(hashlib.sha256(b"/minimal"+hashlib.sha256(raw).digest()).digest()[:16])
    digest[6]=(digest[6]&15)|48
    digest[8]=(digest[8]&63)|128
    return bytes(digest).hex(),uid.hex(),tools
rows=[]
for kind in ("asm","c"):
    arch="x86_64"
    a=read_pair("native",arch,kind,"executable")
    b=read_pair("linux",arch,kind,"executable")
    n=predicted(a); l=predicted(b)
    no=m["compare"](read_pair("native",arch,kind,"executable-no-uuid"),read_pair("linux",arch,kind,"executable-no-uuid"))
    row=dict(source=kind,nativePredicted=n[0],nativeActual=n[1],nativeTools=n[2],linuxPredicted=l[0],linuxActual=l[1],linuxTools=l[2],
             noUuidDifferences=Counter(x["region"] for x in no["differences"]))
    assert n[0]==n[1],row
    assert n[0]!=l[0],row
    assert row["noUuidDifferences"]=={"LC_BUILD_VERSION":4},row
    rows.append(row)
    print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/small-content-uuid-predictions.json").write_text(json.dumps(rows,indent=2)+"\n")
