"""Select observed assembly failures, not hash differences or policy blockers.
Read only verified historical dashboard reports; output reviewable lane keys.
No build commands, no new qualification claims.
"""
import csv
import json
import os
from pathlib import Path

root = Path("dashboard/raw")
limit = int(os.environ.get("MAX_LANES", "8"))
assert 1 <= limit <= 32
decisions = []
seen_sources = []
expected = {
    "retarget-assembly": ("report.tsv", {"sdk", "target", "stage", "replicas"}),
    "research-components": ("report.tsv", {"sdk", "target", "mode", "replica1", "replica2"}),
    "minimal-assembly": ("replicas.tsv", {"app", "target", "sdk", "status"}),
}

def record(source, family, scope, row, action, reason):
    if row["target"] == "none":
        action = "review-only"
    decisions.append(dict(source=source, family=family, scope=scope,
                          lane=row["sdk"]+"--"+row["target"],
                          action=action, reason=reason))

for source, (filename, columns) in expected.items():
    p = root/source/filename
    if not p.is_file():
        seen_sources.append({"source": source, "status": "missing"})
        continue
    with p.open(newline="") as f:
        rows = csv.DictReader(f, delimiter="\t")
        assert columns <= set(rows.fieldnames or []), (p, rows.fieldnames)
        seen_sources.append({"source": source, "status": "reported"})
        for row in rows:
            if source == "retarget-assembly":
                if row["stage"] == "object" and row["replicas"] == "missing":
                    record(source, "retarget", "all", row, "retry", "object evidence missing")
                elif row["replicas"] in ("missing", "different", "inputs-differ"):
                    record(source, "retarget", "all", row, "review-only",
                           row["stage"] + ": " + row["replicas"])
            elif source == "research-components":
                states = (row["replica1"], row["replica2"])
                if "unavailable" in states:
                    record(source, "research", "all", row, "retry", "replica evidence missing")
                elif any("failed" in v or "error" in v for v in states):
                    record(source, "research", "all", row, "review-only", "recorded component failure")
            elif row["app"] == "handmade-c":
                scope = "isim-device" if row["sdk"] == "isim" and row["target"] == "arm64-apple-ios17.0" else "all"
                if row["status"] == "missing-or-failed":
                    record(source, "minimal", scope, row, "retry", "missing or failed build")
                elif row["status"] in ("different", "inputs-differ"):
                    record(source, "minimal", scope, row, "review-only", row["status"])

holds = json.loads(Path("retry-holds.json").read_text())
for d in decisions:
    if d["action"] != "retry":
        continue
    for hold in holds:
        if hold["active"] and hold["family"] == d["family"] and hold["lane"] == d["lane"]:
            d["action"] = "review-only"
            d["reason"] = hold["reason"]
            d["failureRun"] = hold["run"]
            d["failureJobs"] = hold["jobs"]
            break

selected = {}
remaining = limit
for d in sorted(decisions, key=lambda d: (d["family"], d["scope"], d["lane"], d["reason"])):
    if d["action"] != "retry":
        continue
    key = d["family"] + ":" + d["scope"]
    lanes = selected.setdefault(key, [])
    if d["lane"] in lanes:
        continue
    if remaining:
        lanes.append(d["lane"])
        remaining -= 1
    else:
        d["action"] = "deferred-limit"
selected = {k:v for k,v in selected.items() if v}
out = {"schema":"assembly-retry-v1", "dashboardRun":os.environ["DASHBOARD_RUN"],
       "sources":seen_sources, "selected":selected, "decisions":decisions}
Path("retry-plan.json").write_text(json.dumps(out, indent=2)+"\n")
print(json.dumps(out, indent=2))
