"""Strict original-output parity between historical and consolidated UUID paths."""
import hashlib,json,runpy
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
sha=lambda b:hashlib.sha256(b).hexdigest()
def read(p):
    b=p.read_bytes()
    assert sha(b)==(p.parent/"SHA256SUMS").read_text().split()[0],p
    return b
rows=[]
for arch in ("arm64","x86_64"):
    cases=[(v,"minimal") for v in ("executable","executable-no-uuid","unsigned-salt","signed","signed-salt","dylib-unsigned","dylib-signed","bundle-unsigned","bundle-signed")]
    cases += [(f"debug-size{size}/{kind}-{mode}","fixture") for size in (0,49152) for kind in ("executable","dylib","bundle") for mode in ("unsigned","signed")]
    for case,leaf in cases:
        images=[read(Path(f"inputs/{route}-{r}/modern/{arch}/asm/{case}/{leaf}")) for route in ("incremental","consolidated") for r in (1,2)]
        row={"arch":arch,"case":case,"bytes":len(images[0]),"sha256":sha(images[0]),"allFourEqual":all(b==images[0] for b in images)}
        rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==42
Path("report").mkdir(exist_ok=True)
Path("report/uuid-patch-output-parity.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Historical versus consolidated original output parity",sum(r["allFourEqual"] for r in rows),"of",len(rows))
assert all(r["allFourEqual"] for r in rows)
# Compare actual native and consolidated large binaries; no normalization.
large=[]
for arch,lane in (("arm64","arm64-ios"),("x86_64","x86_64-ios-simulator")):
    for size in (2097152,8388608,16777216):
        for mode in ("unsigned","signed"):
            a,b=[read(Path(f"inputs/native-{r}/{lane}/size{size}/{mode}/fixture")) for r in (1,2)]
            c,d=[read(Path(f"inputs/consolidated-{r}/modern/{arch}/asm/large-size{size}/{mode}/fixture")) for r in (1,2)]
            assert a==b and c==d
            nu,no,nt,nc,ns=u["info"](a);cu,co,ct,cc,cs=u["info"](c)
            counts={"LC_UUID":0,"signature":0,"other":0}
            for i,(x,y) in enumerate(zip(a,c)):
                if x==y:continue
                key="LC_UUID" if no==co and no<=i<no+16 else "signature" if i>=ns and i>=cs else "other"
                counts[key]+=1
            row={"arch":arch,"payloadBytes":size,"mode":mode,"sizes":[len(a),len(c)],"sizeDifference":len(c)-len(a),"strictEqual":a==c,"nativeTools":nt,"candidateTools":ct,"overlapDifferenceRegions":counts}
            large.append(row);print(json.dumps(row),flush=True)
Path("report/multimeg-native-original-differences.json").write_text(json.dumps(large,indent=2)+"\n")
assert len(large)==12
