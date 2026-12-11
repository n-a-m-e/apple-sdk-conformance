"""Original, same-run evidence only. No qualification from historical results."""
import csv,filecmp,hashlib,json,os,tarfile,runpy,xml.etree.ElementTree as ET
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
        d,n=line.split(maxsplit=1)
        n=n.removeprefix("./")
        assert n not in manifest and not Path(n).is_absolute() and ".." not in Path(n).parts
        assert digest((root/n).read_bytes())==d
        manifest[n]=d
    assert json.loads((root/"case.json").read_text())==(case|{"replica":replica})
    for n in ("main.o","executable","payload.tar","source.sha256","compiler.sha256","linker.sha256","sdk.json","linker.json","profile.json"): assert n in manifest
    with tarfile.open(root/"payload.tar") as tar:
        app=json.loads((root/"app.json").read_text())
        leaf=app["leaf"]
        if case["bundle"]:
            name=app["bundleName"]
            expected=[name,name+"/Info.plist",name+"/"+leaf]
        else: expected=[leaf]
        assert set(tar.getnames())==set(expected) and len(tar.getnames())==len(expected)
        assert tar.extractfile(expected[-1]).read()==(root/"executable").read_bytes()
    provenance={n:manifest[n] for n in ("source.sha256","compiler.sha256","linker.sha256","sdk.json","linker.json","profile.json")}
    for n in ("sdk-build.txt","sdk-original.hash","sdk-linked.hash","aligned-stub.sha256"):
        if (root/n).is_file(): provenance[n]=digest((root/n).read_bytes())
    assert all(n in manifest for n in provenance)
    metadata=runpy.run_path("scripts/macho-build-metadata.py")["build_metadata"]((root/"executable").read_bytes())
    return {"manifest":manifest,"provenance":provenance,"root":str(root),"buildMetadata":metadata},"complete"
selected=[c for c in plan["cases"] if c["selected"]]
observed={}
for c in selected:
    pairs=[load(c,r) for r in (1,2)]
    a,b=[p[0] for p in pairs]
    equal=bool(a and b and a["provenance"]==b["provenance"] and all(a["manifest"][k]==b["manifest"][k] and filecmp.cmp(Path(a["root"])/k,Path(b["root"])/k,shallow=False) for k in ("main.o","executable","payload.tar")))
    observed[c["id"]]={"case":c,"replicas":[p[1] for p in pairs],"independentEqual":equal,"first":a,"second":b}
for c in selected:
    row=observed[c["id"]]; ref=observed[c["ref"]]
    a=row["first"]; b=ref["first"]
    compared=row["independentEqual"] and ref["independentEqual"] and a["manifest"]["source.sha256"]==b["manifest"]["source.sha256"] and a["manifest"]["profile.json"]==b["manifest"]["profile.json"]
    row["referenceComparable"]=compared
    for key,field in (("main.o","objectEqual"),("executable","executableEqual"),("payload.tar","payloadEqual")):
        row[field]=(a["manifest"][key]==b["manifest"][key] and filecmp.cmp(Path(a["root"])/key,Path(b["root"])/key,shallow=False)) if compared else None
    row["officialEquality"]=bool(not c["reference"] and compared and row["payloadEqual"] and c["identity"]=="genuine" and c["sdkStage"]=="original" and c["alignment"]=="original" and c["bundle"] and c["ref"].endswith("apple-modern-original"))
    row["classification"]="synthetic-identity-diagnostic" if c["identity"]=="synthetic" else "metadata-aligned-diagnostic" if c["alignment"]=="aligned" else "retargeted-sdk-diagnostic" if c["sdkStage"]=="retargeted" else "original-input"
    row["runtime"]="not-tested"
    if compared:
        row["buildMetadataEqual"]=a["buildMetadata"]==b["buildMetadata"]
    row["expectations"]=[e for e in expectations if e.get("case")==c["id"]]
regressions=[]
for case in plan["regressionCases"]:
    outcomes=[]
    for replica in (1,2):
        root=Path("results")/f"result-{case['id']}-{replica}"
        if not (root/"lit.xml").is_file() or not (root/"SHA256SUMS").is_file():
            outcomes.append({"status":"missing"});continue
        assert (root/"run.txt").read_text().strip()==os.environ["GITHUB_RUN_ID"]
        assert (root/"commit.txt").read_text().strip()==os.environ["GITHUB_SHA"]
        assert json.loads((root/"case.json").read_text())==case|{"replica":replica}
        for line in (root/"SHA256SUMS").read_text().splitlines():
            d,n=line.split(maxsplit=1)
            assert not Path(n).is_absolute() and ".." not in Path(n).parts
            assert digest((root/n).read_bytes())==d
        assert json.loads((root/"source.json").read_text())==json.loads(Path("tests/upstream-macho/suite.json").read_text())
        expected=set(json.loads((root/"source.json").read_text())["tests"])
        tests={}
        for t in ET.parse(root/"lit.xml").iter("testcase"):
            name=t.attrib["name"].rsplit("/",1)[-1]
            assert name not in tests
            tests[name]="FAIL" if t.find("failure") is not None else "ERROR" if t.find("error") is not None else "SKIPPED" if t.find("skipped") is not None else "PASS"
        outcomes.append({"status":"complete" if set(tests)==expected else "incomplete","tests":tests,"exit":int((root/"lit.exit").read_text()),"linker":(root/"linker.sha256").read_text().strip()})
    regressions.append({"case":case,"replicas":outcomes,"reproduced":all(r["status"]=="complete" for r in outcomes) and outcomes[0]==outcomes[1],"qualification":False})
report=Path("report");report.mkdir(exist_ok=True)
(report/"results.json").write_text(json.dumps({"plan":plan,"contract":contract,"observations":list(observed.values()),"upstreamRegressions":regressions},indent=2)+"\n")
with (report/"results.tsv").open("w") as stream:
    w=csv.writer(stream,delimiter="\t");w.writerow(["case","classification","replicas","independentEqual","objectEqual","executableEqual","payloadEqual","officialEquality","runtime"])
    for id,row in observed.items(): w.writerow([id,row["classification"],",".join(row["replicas"]),*[row[k] for k in ("independentEqual","objectEqual","executableEqual","payloadEqual","officialEquality","runtime")]])
print("Selected cases:",len(selected),"excluded:",len(plan["cases"])-len(selected))
print("Independent matches:",sum(r["independentEqual"] for r in observed.values()))
assert all(observed[c["id"]]["independentEqual"] for c in selected if c["reference"]), "Mandatory fresh reference reproducibility failed"
