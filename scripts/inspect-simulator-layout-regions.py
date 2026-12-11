"""Classify original simulator variants and inspect verified native UUID controls."""
from pathlib import Path
import json, runpy, tarfile
from collections import Counter

m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
compare, verified = m["compare"], m["verified"]
root=Path("inputs")
native=[root/f"sim-native-{r}" for r in (1,2)]
linux=[root/f"sim-linux-{r}" for r in (1,2)]
nobj=[verified(p/"main.o",p/"object.sha256") for p in native]
assert nobj[0]==nobj[1]
for p in linux:
    assert verified(p/"main.o",p/"object.sha256")==nobj[0]
    assert (p/"profile.json").read_bytes()==(native[0]/"profile.json").read_bytes()
    assert (p/"source-hash.txt").read_bytes()==(native[0]/"source-hash.txt").read_bytes()
def payload(p):
    archive=verified(p/"payload.tar",p/"SHA256SUMS")
    with tarfile.open(p/"payload.tar") as tar:
        exe=tar.extractfile("handmade-ios.app/handmade-ios").read()
    return archive,exe
n=payload(native[0]/"default")
assert n==payload(native[1]/"default")
rows={}
for variant in ("default","pad40","pad50","pad60"):
    l=payload(linux[0]/variant)
    assert l==payload(linux[1]/variant)
    result=compare(n[1],l[1])
    result["strictPayloadEqual"]=n[0]==l[0]
    result["regionCounts"]=dict(Counter(x["region"] for x in result["differences"]))
    rows[variant]=result
    print(variant,"sizes",result["sizes"],"byte differences",result["overlapDifferences"],"regions",result["regionCounts"],"changed sections",len(result["sectionsChanged"]),"strict payload",result["strictPayloadEqual"])
    if variant=="pad50":
        print("pad50 exact differences",json.dumps(result["differences"]))
print("Native simulator UUID hypotheses",u["matches"](n[1],b"handmade-ios"))
for variant in ("same-path","other-leaf","headerpad-large","optimized-object"):
    blobs=[verified(p/"probes"/variant/"output",p/"probes"/variant/"output.sha256") for p in native]
    assert blobs[0]==blobs[1]
    print("Native simulator",variant,"UUID hypotheses",u["matches"](blobs[0],b"handmade-other" if variant=="other-leaf" else b"handmade-ios"))
Path("report").mkdir(exist_ok=True)
Path("report/simulator-regions.json").write_text(json.dumps(rows,indent=2)+"\n")
