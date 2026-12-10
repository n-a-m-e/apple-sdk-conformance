"""Use successful historical runner durations; no timing estimate is invented."""
import datetime as dt
import json
import re
import sys
from collections import defaultdict
rows = defaultdict(list)
for page in json.load(sys.stdin):
    for j in page["jobs"]:
        if j.get("conclusion") != "success":
            continue
        m = re.search(r"(?:^| / )([^/]+) / ([A-Za-z0-9._-]+) / replica [12]$", j["name"])
        if not m or not j.get("started_at") or not j.get("completed_at"):
            continue
        sdk, target = (x.strip() for x in m.groups())
        if not re.fullmatch(r"[A-Za-z0-9._-]+", sdk):
            continue
        if target != "none" and "-apple-" not in target:
            continue
        seconds = int((dt.datetime.fromisoformat(j["completed_at"]) - dt.datetime.fromisoformat(j["started_at"])).total_seconds())
        if seconds > 0:
            rows[sdk+"--"+target].append(seconds)
print(json.dumps({k: max(v) for k,v in sorted(rows.items())}))
