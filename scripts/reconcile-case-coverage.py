"""Compare explicitly planned assembly jobs against GitHub job conclusions.

Job execution is not application qualification. Missing, duplicate or failed
jobs never count as successful. Retry recommendations keep replica cohorts.
"""
import collections
import json
import re
import sys
from pathlib import Path

def reconcile(plan, pages, holds):
    expected = {c["id"]: c for c in plan["cases"]}
    observed = collections.defaultdict(list)
    extras = []
    for page in pages:
        for j in page["jobs"]:
            match = re.search(r"(?:^| / )(research|retarget|minimal|linker|clean-link) / ([A-Za-z0-9._-]+) / ([A-Za-z0-9._-]+) / replica ([12])$", j["name"])
            if not match:
                continue
            identity = "/".join(match.groups())
            if identity not in expected:
                extras.append({"case":identity,"job":j["id"]})
            else:
                observed[identity].append(j)
    cases = []
    pending = set()
    for identity, case in sorted(expected.items()):
        jobs = observed[identity]
        if len(jobs) != 1:
            state = "missing" if not jobs else "duplicate"
        else:
            j = jobs[0]
            state = j.get("conclusion") or j.get("status") or "unknown"
        cases.append(dict(case, execution=state, jobs=[j["id"] for j in jobs]))
        if state != "success" and case["family"] in ("research","retarget","minimal"):
            pending.add(case["cohort"])
    retry = []
    for cohort in sorted(pending):
        members = [c for c in cases if c["cohort"] == cohort]
        c = members[0]
        lane = c["subject"]+"--"+c["target"]
        hold = next((h for h in holds if h["active"] and h["family"]==c["family"] and h["lane"]==lane),None)
        retry.append({"family":c["family"],"scope":c["scope"],"lane":lane,"caseIds":[m["id"] for m in members],
                      "reviewOnly":bool(hold or c["contract"]=="audit-only" or any(m["execution"]=="duplicate" for m in members)),
                      "reason":hold["reason"] if hold else "incomplete-or-unsuccessful-execution"})
    return {"meaning":"Job execution coverage only; no new native qualification", "counts":dict(collections.Counter(c["execution"] for c in cases)), "cases":cases, "unexpectedJobs":extras, "retry":retry}

if __name__=="__main__":
    plan,pages,holds=(json.loads(Path(p).read_text()) for p in sys.argv[1:])
    print(json.dumps(reconcile(plan,pages,holds),indent=2))
