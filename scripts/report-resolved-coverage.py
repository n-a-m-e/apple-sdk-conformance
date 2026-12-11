"""Join resolved selection and observed job evidence, never infer qualification."""
import collections
import json
import sys
from pathlib import Path

def combine(plan, observed):
    selected={c["id"] for c in plan["cases"] if c["selection"]=="selected"}
    by_id={c["id"]:c for c in observed["cases"]}
    if set(by_id)!=selected or len(by_id)!=len(observed["cases"]):
        raise ValueError("Selected and observed case contracts differ")
    cases=[]
    for c in plan["cases"]:
        o=by_id.get(c["id"])
        if o and o["executionSha256"]!=c["executionSha256"]:
            raise ValueError("Execution fingerprint changed")
        cases.append(dict(c,execution=o["execution"] if o else "not-selected",
                          jobs=o["jobs"] if o else [],qualification="not-assessed-by-job-coverage"))
    return {"sourceCommit":plan["sourceCommit"],"planSha256":plan["planSha256"],
            "selectionCounts":dict(collections.Counter(c["selection"] for c in cases)),
            "executionCounts":dict(collections.Counter(c["execution"] for c in cases)),
            "qualificationCounts":{"not-assessed-by-job-coverage":len(cases)},
            "cases":cases,"unexpectedJobs":observed["unexpectedJobs"],
            "qualificationEvidence":"Separate immutable mandatory comparison contracts; no job-level promotion"}

if __name__=="__main__":
    plan,observed=(json.loads(Path(p).read_text()) for p in sys.argv[1:])
    print(json.dumps(combine(plan,observed),indent=2))
