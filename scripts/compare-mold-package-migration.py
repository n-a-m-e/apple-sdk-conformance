"""Exact original-file parity with immutable historical artifacts; never normalize."""
import hashlib,json,sys
from pathlib import Path
plan=json.loads(Path(sys.argv[1]).read_text())
rows=[]
for profile in plan["profiles"]:
    name=profile["id"]; tree=profile["tree"]
    old=[Path(f"historical/{name}-{r}") for r in (1,2)]
    new=[Path(f"inputs/mold-package-{name}-{r}") for r in (1,2)]
    def outputs(root):
        # The existing runners record one executable per SHA256SUMS manifest.
        result={}
        for manifest in (root/tree).rglob("SHA256SUMS"):
            digest,filename=manifest.read_text().split()
            path=manifest.parent/filename
            assert hashlib.sha256(path.read_bytes()).hexdigest()==digest,path
            result[str(path.relative_to(root))]=digest
        return result
    expected=[outputs(p) for p in old]
    actual=[outputs(p) for p in new]
    assert expected[0]==expected[1] and len(expected[0])>0,name
    for path,digest in expected[0].items():
        row={"profile":name,"path":path,"referenceSHA256":digest,"historicalRun":profile["run"],"exact":all(a.get(path)==digest for a in actual)}
        rows.append(row)
        print(json.dumps(row),flush=True)
    assert len(expected[0])>= (52 if name=="uuid" else 8)
    # No missing or extra outputs, and verify identical immutable input manifests.
    for p,q in zip(old,new):
        assert outputs(p)==outputs(q),name
        for manifest in (p/tree).rglob("inputs.sha256"):
            assert manifest.read_bytes()==(q/manifest.relative_to(p)).read_bytes(),manifest
    for f in ("patch.sha256","mold.Cargo.lock"):
        assert (new[0]/f).read_bytes()==(new[1]/f).read_bytes()
    if name=="synthetic":
        for p,q in zip(old,new):
            assert (p/"metadata-compatibility.json").read_bytes()==(q/"metadata-compatibility.json").read_bytes()
Path("report").mkdir(exist_ok=True)
Path("report/mold-package-parity.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Exact original outputs",sum(r["exact"] for r in rows),"of",len(rows))
