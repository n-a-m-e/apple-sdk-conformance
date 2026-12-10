"""Compare observed build timing across two identical-lane shard executions."""
import collections
import datetime as dt
import json
import re
import sys

def read(path):
    result=collections.defaultdict(dict)
    for page in json.load(open(path)):
        for j in page["jobs"]:
            m=re.search(r"(?:^| / )(research|retarget) / ([A-Za-z0-9._-]+) / ([A-Za-z0-9._-]+) / replica ([12])$",j["name"])
            if not m:
                continue
            family,sdk,target,replica=m.groups()
            key=f"{sdk}--{target}--{replica}"
            if key in result[family]:
                raise ValueError("Duplicate job "+key)
            if j["conclusion"]!="success":
                raise ValueError("Incomplete build "+key)
            a=dt.datetime.fromisoformat(j["started_at"])
            b=dt.datetime.fromisoformat(j["completed_at"])
            shard=re.search(r" / (?:research|retarget) \((\d+), \d+\) /",j["name"])
            result[family][key]=(a,b,shard.group(1) if shard else "unknown")
    return result

def stats(rows):
    times=collections.defaultdict(int)
    for a,b,shard in rows.values():
        times[shard]+=int((b-a).total_seconds())
    return dict(jobs=len(rows),build_span_seconds=int((max(b for a,b,s in rows.values())-min(a for a,b,s in rows.values())).total_seconds()),runner_seconds=sum(times.values()),max_shard_runner_seconds=max(times.values()),shard_runner_seconds=dict(times))

def main():
    weighted,unweighted=map(read,sys.argv[1:])
    results={}
    for family,count in (("research",8),("retarget",2)):
        a,b=weighted[family],unweighted[family]
        if len(a)!=count or set(a)!=set(b):
            raise ValueError("Different or incomplete lane sets: "+family)
        results[family]={"weighted":stats(a),"unweighted":stats(b),"same_lane_set":True}
    print(json.dumps({"method":"separate hosted workflow runs; observational, includes intervening queue delays; not controlled same-commit benchmark","results":results},indent=2))

if __name__=="__main__":
    main()
