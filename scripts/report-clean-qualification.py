"""Report actual comparison-row qualification separately from runner coverage."""
import csv
import json
import sys
from pathlib import Path

def collect(plan, reports, required):
    routes={c["subject"] for c in plan["cases"] if c["selection"]=="selected" and c["family"]=="clean-link"}
    result=[]
    for route in sorted(routes):
        path=reports/route/"report.tsv"
        if not path.is_file():
            result.append({"route":route,"status":"report-unavailable","qualification":False})
            continue
        with path.open(newline="") as f:
            rows=list(csv.DictReader(f,delimiter="\t"))
        if not rows: raise ValueError("Empty clean report")
        seen=set()
        exact=[]
        for row in rows:
            key=tuple(row[k] for k in ("target","candidate","stage","classification"))
            if key in seen: raise ValueError("Duplicate clean report row")
            seen.add(key)
            match=row["vs-classic" if route=="classic" else "vs-modern"]=="identical"
            if match and row["classification"]=="fresh-candidate-object" and row["replicas"]=="identical":
                exact.append(row)
        item={"route":route,"status":"comparison-reported","observedVariants":len(rows),"strictFreshExactRows":len(exact),"exactRows":exact,
              "meaning":"Fresh-candidate-object comparison rows; not distinct SDKs or runtime qualification"}
        if route=="classic":
            mandatory=set(next(c["requiredRows"] for c in required if c["group"]=="full-clean-classic"))
            actual={"\t".join(row.values()) for row in exact}
            item["historicalMandatory"]={"required":len(mandatory),"preserved":len(mandatory&actual),"missing":sorted(mandatory-actual)}
        result.append(item)
    return {"scope":"current-run clean comparison evidence only","routes":result,"jobSuccessIsQualification":False}

if __name__=="__main__":
    plan=json.loads(Path(sys.argv[1]).read_text())
    required=json.loads(Path("tests/qualification/required-rows.json").read_text())
    print(json.dumps(collect(plan,Path(sys.argv[2]),required),indent=2))
