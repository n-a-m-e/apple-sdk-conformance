"""Emit LNT v2 custom-metric reports from verified historical CI timings."""
import json
import sys
from pathlib import Path

source, destination = map(Path,sys.argv[1:])
data=json.loads(source.read_text())
destination.mkdir(parents=True,exist_ok=True)
runs={"weighted":("48673929631","df188f247c0c687d3b7467ed85950b1fbd801902"),"unweighted":("48675368479","301529abcfae62aee77169d2eab534698cb3828e")}
metrics=("runner_seconds","build_span_seconds","max_shard_runner_seconds")
for policy,(run,commit) in runs.items():
    tests=[]
    for family,count in (("research",8),("retarget",2)):
        cohort=data["results"][family]
        assert cohort["same_lane_set"] and cohort[policy]["jobs"]==count
        values={metric:cohort[policy][metric] for metric in metrics}
        assert all(isinstance(x,int) and x>0 for x in values.values())
        tests.append(dict(name=f"{family}/{policy}",**values))
    report={"format_version":"2","machine":{"name":"github-hosted-linux-observational","runner_type":"ubuntu-24.04"},
            "run":{"workflow_run_id":run,"commit":commit,"measurement":"job elapsed time; not isolated compiler performance","scheduling_policy":policy},"tests":tests}
    (destination/f"{policy}.json").write_text(json.dumps(report,indent=2)+"\n")
    print(json.dumps(report))
