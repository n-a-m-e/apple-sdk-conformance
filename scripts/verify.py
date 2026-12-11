"""Original, same-run evidence only. No qualification from historical results."""
import csv,hashlib,json,os,tarfile
from pathlib import Path
plan=json.loads(Path("plan.json").read_text())
contract=json.loads(Path("tests/mandatory.json").read_text())
expectations=json.loads(Path("tests/expectations.json").read_text())["expectations"]
def digest(b): return hashlib.sha256(b).hexdigest()
def load(case,replica):
    root=Path("results")/f"result-{case['id']}-{replica}"
    if not (root/"status.txt").is_file():
        return None,(root/"failure-stage.txt").read_text().strip() if (root/"failure-stage.txt").is_file() else "missing"
    assert (root/"status.txt").read_text().strip()=="complete"
    assert (root/"run.txt").read_text().strip()==os.environ["GITHUB_RUN_ID"]
    assert (root/"commit.txt").read_text().strip()==os.environ["GITHUB_SHA"]
    manifest={}
    for line in (root/"SHA256SUMS").read_text().splitlines():
        d,n=line.split()
        assert n not in manifest and "/" not in n
        assert digest((root/n).read_bytes())==d
        manifest[n]=d
    assert json.loads((root/"case.json").read_text())==(case|{"replica":replica})
    for n in ("main.o","executable","payload.tar","source.sha256","compiler.sha256","linker.sha256","sdk.json","linker.json","profile.json"): assert n in manifest
    with tarfile.open(root/"payload.tar") as tar:
        expected=["handmade-ios.app","handmade-ios.app/Info.plist","handmade-ios.app/handmade-ios"] if case["app"]=="handmade" else ["minimal"]
        assert set(tar.getnames())==set(expected) and len(tar.getnames())==len(expected)
        assert tar.extractfile(expected[-1]).read()==(root/"executable").read_bytes()
    provenance={n:manifest[n] for n in ("source.sha256","compiler.sha256","linker.sha256","sdk.json","linker.json","profile.json")}
    for n in ("sdk-build.txt","sdk-original.hash","sdk-linked.hash","aligned-stub.sha256"):
        if (root/n).is_file(): provenance[n]=digest((root/n).read_bytes())
    return {"manifest":manifest,"provenance":provenance},"complete"
selected=[c for c in plan["cases"] if c["selected"]]
observed={}
for c in selected:
    pairs=[load(c,r) for r in (1,2)]
    a,b=[p[0] for p in pairs]
    equal=bool(a and b and a["provenance"]==b["provenance"] and all(a["manifest"][k]==b["manifest"][k] for k in ("main.o","executable","payload.tar")))
    observed[c["id"]]={"case":c,"replicas":[p[1] for p in pairs],"independentEqual":equal,"first":a,"second":b}
for c in selected:
    row=observed[c["id"]]; ref=observed[c["ref"]]
    a=row["first"]; b=ref["first"]
    compared=row["independentEqual"] and ref["independentEqual"]
    row["referenceComparable"]=compared
    for key,field in (("main.o","objectEqual"),("executable","executableEqual"),("payload.tar","payloadEqual")):
        row[field]=a["manifest"][key]==b["manifest"][key] if compared else None
    row["officialEquality"]=bool(not c["reference"] and compared and row["payloadEqual"] and c["identity"]=="genuine" and c["sdkStage"]=="original" and c["alignment"]=="original" and c["app"]=="handmade" and c["ref"].endswith("apple-modern-original"))
    row["classification"]="synthetic-identity-diagnostic" if c["identity"]=="synthetic" else "metadata-aligned-diagnostic" if c["alignment"]=="aligned" else "retargeted-sdk-diagnostic" if c["sdkStage"]=="retargeted" else "original-input"
    row["runtime"]="not-tested"
    row["expectations"]=[e for e in expectations if e.get("case")==c["id"]]
report=Path("report");report.mkdir(exist_ok=True)
(report/"results.json").write_text(json.dumps({"plan":plan,"contract":contract,"observations":list(observed.values())},indent=2)+"\n")
with (report/"results.tsv").open("w") as stream:
    w=csv.writer(stream,delimiter="\t");w.writerow(["case","classification","replicas","independentEqual","objectEqual","executableEqual","payloadEqual","officialEquality","runtime"])
    for id,row in observed.items(): w.writerow([id,row["classification"],",".join(row["replicas"]),*[row[k] for k in ("independentEqual","objectEqual","executableEqual","payloadEqual","officialEquality","runtime")]])
print("Selected cases:",len(selected),"excluded:",len(plan["cases"])-len(selected))
print("Independent matches:",sum(r["independentEqual"] for r in observed.values()))
assert all(observed[c["id"]]["independentEqual"] for c in selected if c["reference"]), "Mandatory fresh reference reproducibility failed"
