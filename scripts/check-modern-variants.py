"""Record mandatory diagnostic variant identities without promoting native matches."""
import csv,json,sys
from pathlib import Path

def rows(path,kind):
    with path.open() as f:
        reader=csv.DictReader(f,delimiter="\t")
        key=("target","candidate","classification","stage") if kind=="clean" else ("tool","target","sdk","classification","variant")
        out={}
        for r in reader:
            identity="/".join(r[k] for k in key)
            if identity in out: raise ValueError("duplicate variant "+identity)
            out[identity]=r
        if not out: raise ValueError("empty variant report")
        return out

def compare(kind,baseline,actual):
    old,new=rows(baseline,kind),rows(actual,kind)
    checks=[]
    for k,r in sorted(old.items()):
        modern=r["vs-modern" if kind=="clean" else "vs-native-modern"]
        replica=r["replicas" if kind=="clean" else "reproducible"]
        strict=kind=="clean" and r["classification"]=="fresh-candidate-object" and replica=="identical" and modern=="identical"
        checks.append({"id":k,"baselineReplica":replica,"baselineModern":modern,"historicalStrictModernRow":strict,"state":"missing" if k not in new else "preserved" if r==new[k] else "changed"})
    return {"kind":kind,"cases":checks,"required":len(old),"observed":len(new),"missing":sum(c["state"]=="missing" for c in checks),"changed":sum(c["state"]=="changed" for c in checks),"historicalStrictModernRows":sum(c["historicalStrictModernRow"] for c in checks),"qualification":False}

if __name__=="__main__":
    kind,old,new,*group=sys.argv[1:]
    report=compare(kind,Path(old),Path(new))
    if group:
        catalogue=json.loads((Path(__file__).resolve().parents[1]/"tests/qualification/modern-required-cases.json").read_text())
        required=next(x["cases"] for x in catalogue if x["id"]==group[0])
        if [{**c,"state":"preserved"} for c in report["cases"]]!=required:
            raise ValueError("Historical diagnostic baseline identity changed")
    print(json.dumps(report,indent=2))
    sys.exit(1 if report["missing"] or report["changed"] else 0)
