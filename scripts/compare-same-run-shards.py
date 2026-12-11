"""Same-run, same-commit observational benchmark; no causal speedup claim."""
import json,sys,re,datetime as dt
from collections import defaultdict
arms=defaultdict(dict)
for page in json.load(open(sys.argv[1])):
    for j in page["jobs"]:
        m=re.search(r"^controlled-research \((weighted|unweighted)\).* / research / ([A-Za-z0-9._-]+) / ([A-Za-z0-9._-]+) / replica ([12])$",j["name"])
        if not m: continue
        policy,sdk,target,replica=m.groups()
        key=(sdk,target,replica)
        assert key not in arms[policy] and j["conclusion"]=="success"
        a=dt.datetime.fromisoformat(j["started_at"])
        b=dt.datetime.fromisoformat(j["completed_at"])
        arms[policy][key]=(a,b)
assert len(arms["weighted"])==8 and set(arms["weighted"])==set(arms["unweighted"])
result={}
for policy,rows in arms.items():
    result[policy]={"jobs":len(rows),"runner_seconds":sum(int((b-a).total_seconds()) for a,b in rows.values()),"build_span_seconds":int((max(b for a,b in rows.values())-min(a for a,b in rows.values())).total_seconds())}
print(json.dumps({"method":"same workflow run and commit; sequential policy arms; independent hosted runners; identical report rows; observational timing","results":result},indent=2))
