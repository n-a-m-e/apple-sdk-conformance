"""Historical comparison review; never infer exact equality from workflow success."""
import csv, json, os
from collections import Counter
from pathlib import Path
root=Path("dashboard/raw")
coverage=list(csv.DictReader(open("dashboard/coverage.tsv"),delimiter="\t"))
allowed={r["tool"]["id"]+"--"+r["target"] for r in json.load(open("allowed-linker-lanes.json"))["include"] if r["tool"]["kind"]!="xcode-required"}
decisions=[]
seen=set()
candidates={}
# A later/other successful observation of the exact variant supersedes a
# historical incomplete replica. The complete source history stays visible.
for p in sorted(root.glob("**/results.tsv")):
    with p.open() as f:
        rows=csv.DictReader(f,delimiter="\t")
        if not {"tool","target","sdk","classification","variant","replica1","replica2","reproducible"} <= set(rows.fieldnames or []):
            continue
        for r in rows:
            key=tuple(r[k] for k in ("tool","target","sdk","classification","variant"))
            if r["replica1"]==r["replica2"]=="linked":
                seen.add(key)
            elif r["sdk"]!="-" and sorted((r["replica1"],r["replica2"]))==["linked","missing"]:
                candidates[key]=str(p.relative_to(root))
def add(source,kind,lane,variant,action,reason):
    decisions.append(dict(source=source,family=kind,lane=lane,variant=variant,action=action,reason=reason))
for c in coverage:
    source=c["source"]
    d=root/source
    schema=c["schema"]
    if c["status"]!="reported":
        add(source,schema,"-","-","review-only","report unavailable")
        continue
    if schema=="relink-diagnostic":
        for p in sorted(d.rglob("results.tsv")):
            for r in csv.DictReader(p.open(),delimiter="\t"):
                if not {"tool","target","sdk","classification","variant","replica1","replica2","reproducible"} <= r.keys(): continue
                key=tuple(r[k] for k in ("tool","target","sdk","classification","variant"))
                lane=r["tool"]+"--"+r["target"]
                if lane not in allowed or r["sdk"]=="-": continue # unavailable or unselected target is not retryable
                variant="/".join(key[2:])
                if key in candidates and key not in seen:
                    add(source,schema,lane,variant,"retry-candidate","one linked replica, other missing; no complete observation")
                elif r["reproducible"]=="identical" and r["vs-native-modern"]=="different":
                    add(source,schema,lane,variant,"investigate","reproducible modern mismatch")
                elif r["replica1"]!=r["replica2"] or r["reproducible"]!="identical":
                    add(source,schema,lane,variant,"review-only","incomplete or nonreproducible diagnostic")
    elif schema in ("classic-dashboard","fresh-comparison","open-llvm-comparison","classic-standard","classic-tinygo"):
        for p in sorted(d.rglob("*.tsv")):
            if p.name not in ("report.tsv","results.tsv"): continue
            for r in csv.DictReader(p.open(),delimiter="\t"):
                if "replicas" not in r: continue
                target=r.get("target") or ({"arm":"arm64-apple-ios17.0","x86":"x86_64-apple-ios17.0-simulator"}.get(source.rsplit("-",1)[-1],"unknown-target"))
                lane=(r.get("candidate") or r.get("sdk") or "tinygo-macos")+"--"+target
                variant=r.get("stage") or r.get("variant") or "-"
                expected="vs-modern" if source=="fresh-modern" else "vs-open-llvm" if schema=="open-llvm-comparison" else "vs-classic"
                match=r.get(expected,r.get("vs-native-classic","not-comparable"))
                if r["replicas"]=="identical" and match=="identical": continue
                if r["replicas"]=="identical" and match=="different":
                    add(source,schema,lane,variant,"investigate","reproducible mismatch; preserve route classification")
                else:
                    add(source,schema,lane,variant,"review-only","missing or inconsistent link evidence; inspect stage before rebuilding")
    elif schema=="cross-host-comparison":
        p=d/"isolation.tsv"
        if p.exists():
            for r in csv.DictReader(p.open(),delimiter="\t"):
                if r.get("complete-bundle")!="identical":
                    add(source,schema,r.get("app","-"),"complete-bundle","review-only","cross-host comparison not identical")
    # Assembly schemas are handled by plan-assembly-retries.py.
limit=int(os.environ.get("MAX_LINKER_PAIRS","2"))
assert 1<=limit<=8
selected=sorted({d["lane"] for d in decisions if d["action"]=="retry-candidate"})[:limit]
for d in decisions:
    if d["action"]=="retry-candidate" and d["lane"] not in selected: d["action"]="deferred-limit"
out={"schema":"historical-retry-v1","dashboardRun":os.environ["DASHBOARD_RUN"],"selected":selected,
     "counts":dict(Counter(d["action"] for d in decisions)),"decisions":decisions}
Path("retry-historical.json").write_text(json.dumps(out,indent=2)+"\n")
print(json.dumps({k:v for k,v in out.items() if k!="decisions"},indent=2))
