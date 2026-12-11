"""Strict comparison of fresh candidate objects and original complete payloads."""
import csv, os, subprocess
from pathlib import Path

def rows(root):
    p=root/"report.tsv"
    return {(r["candidate"],r["stage"]):r for r in csv.DictReader(p.open(),delimiter="\t")} if p.exists() else {}

def equal(a,b):
    return a.is_file() and b.is_file() and subprocess.run(["cmp", "-s", str(a), str(b)]).returncode == 0

def verify(root,manifest):
    helper = Path(__file__).with_name("evidence-common.sh")
    args = ["verify_payload", str(root)] if manifest == "SHA256SUMS" else ["verify_manifest", str(root), manifest]
    subprocess.run(["bash", str(helper), *args], check=True, stdout=subprocess.DEVNULL)

first=os.environ.get("CLEAN_FIRST_ROUTE","classic")
assert first in ("classic","open-llvm")
lines=[f"target\tcandidate\tstage\tclassification\treplicas\tvs-{first}\tvs-modern\tobject-vs-native\tstatus1\tstatus2"]
for target in os.environ.get("CLEAN_TARGETS","arm64-apple-ios17.0 x86_64-apple-ios17.0-simulator").split():
    a=Path("evidence")/f"{os.environ.get('CLEAN_PREFIX','clean-classic')}-{target}-1"
    b=Path("evidence")/f"{os.environ.get('CLEAN_PREFIX','clean-classic')}-{target}-2"
    aa,bb=rows(a),rows(b)
    refs=all(equal(a/f,b/f) for f in (f"native-{first}.tar","native-modern.tar","native.o","profile.json","source-hash.txt","source-inputs.json","linker-version.txt"))
    for optional in ("native-provenance.sha256","linker.sha256","switches.txt"):
        if (a/optional).exists() or (b/optional).exists(): refs=refs and equal(a/optional,b/optional)
    if not aa and not bb:
        lines.append("\t".join([target,"all","missing","blocked","missing","not-comparable","not-comparable","-","missing","missing"]))
    for key in sorted(aa.keys()|bb.keys()):
        sdk,stage=key
        x,y=aa.get(key,{}),bb.get(key,{})
        cl=x.get("classification",y.get("classification","blocked"))
        pair="missing"; classic=modern="not-comparable"
        da,db=a/"fresh"/sdk,b/"fresh"/sdk
        p,q=da/stage,db/stage
        if x.get("status") in ("identical","different") and y.get("status") in ("identical","different") and (p/"payload.tar").exists() and (q/"payload.tar").exists():
            for d in (p,q):
                verify(d,"SHA256SUMS");verify(d,"inputs.sha256")
            verify(da,"provenance.sha256");verify(db,"provenance.sha256")
            pair="inputs-differ"
            if refs and cl==y.get("classification") and equal(da/"provenance.sha256",db/"provenance.sha256") and equal(p/"inputs.sha256",q/"inputs.sha256"):
                pair="identical" if equal(p/"payload.tar",q/"payload.tar") else "different"
                if pair=="identical":
                    classic="identical" if equal(p/"payload.tar",a/f"native-{first}.tar") else "different"
                    modern="identical" if equal(p/"payload.tar",a/"native-modern.tar") else "different"
        lines.append("\t".join([target,sdk,stage,cl,pair,classic,modern,x.get("object-vs-native","-"),x.get("status","missing"),y.get("status","missing")]))
report="\n".join(lines)+"\n"
Path("report.tsv").write_text(report)
print(report)
with open(os.environ["GITHUB_STEP_SUMMARY"],"a") as f:
    f.write("Fresh compiler objects, shared controls and metadata-aligned stages are separate. Provenance and runtime qualification remain separate.\n~~~\n"+report+"~~~\n")
