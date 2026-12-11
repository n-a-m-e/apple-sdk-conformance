"""Reconcile planned shard comparison identities with original reports.

This is report coverage, not a claim of successful builds or native equality.
Missing payloads can legitimately appear as rows with explicit missing status.
"""
import argparse
import collections
import csv
import json
from pathlib import Path

def expected_rows(family, shard):
    rows = shard["matrix"]["include"]
    if shard["count"] != len(rows):
        raise ValueError("Shard count differs from plan")
    cohorts = collections.defaultdict(list)
    for row in rows:
        cohorts[(row["sdk"], row["target"])].append(row["replica"])
    for (sdk, target), replicas in cohorts.items():
        if target != "none" and sorted(replicas) != [1, 2]:
            raise ValueError(f"Incomplete replica cohort: {sdk}/{target}")
    expected = set()
    for row in rows:
        if row["replica"] != 1:
            continue
        sdk, target = row["sdk"], row["target"]
        if family == "research":
            expected.add((sdk,target,row["mode"]))
        else:
            stages = ["object","original","retargeted","aligned","apple-aligned"]
            if sdk == "osxcross-open":
                stages += ["order-dyld_stub_binder","order-_mh_execute_header","corrected-executable-export"]
            if sdk == "minidarwin":
                stages += ["binder-force","runtime-binder-declared"]
            expected.update((sdk,target,stage) for stage in stages)
    return expected

def reconcile(family, plan, reports, namespace=""):
    prefix = "research-component-comparison" if family == "research" else "retarget-comparison"
    keys = ("sdk","target","mode" if family == "research" else "stage")
    seen_shards, seen_cases = set(), set()
    result = []
    for shard in plan:
        number = shard["shard"]
        if number in seen_shards:
            raise ValueError("Duplicate planned shard")
        seen_shards.add(number)
        expected = expected_rows(family,shard)
        if seen_cases & expected:
            raise ValueError("Case assigned to multiple shards")
        seen_cases.update(expected)
        path = reports / f"{namespace}{prefix}-{number}" / "report.tsv"
        actual = collections.Counter()
        if path.is_file():
            with path.open(newline="") as stream:
                reader = csv.DictReader(stream, delimiter="\t")
                for row in reader:
                    actual[tuple(row[k] for k in keys)] += 1
        result.append({"shard":number,"expected":len(expected),"observed":sum(actual.values()),
                       "missing":sorted(expected-set(actual)),
                       "unexpected":sorted(set(actual)-expected),
                       "duplicates":sorted(k for k,n in actual.items() if n>1),
                       "reportPresent":path.is_file()})
    complete = bool(result) and all(r["reportPresent"] and not any(r[k] for k in ("missing","unexpected","duplicates")) for r in result)
    return {"family":family,"coverageComplete":complete,"qualification":False,
            "requiredRows":len(seen_cases),"shards":result}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("family",choices=("research","retarget"))
    p.add_argument("plan",type=Path)
    p.add_argument("reports",type=Path)
    p.add_argument("--namespace",default="")
    args=p.parse_args()
    report=reconcile(args.family,json.loads(args.plan.read_text()),args.reports,args.namespace)
    print(json.dumps(report,indent=2))
    return 0 if report["coverageComplete"] else 1

if __name__=="__main__":
    raise SystemExit(main())
