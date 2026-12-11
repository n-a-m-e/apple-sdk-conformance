"""Unique registered candidate observations from verified clean-comparison reports only."""
import csv
import json
import sys
from pathlib import Path

def summarize(root, lanes):
    aliases = {r["route"]: r["candidate"] for r in lanes}
    result = {}
    for source in ("fresh-classic", "fresh-classic-full-parity", "fresh-modern"):
        path = root / source / "report.tsv"
        if not path.is_file():
            result[source] = {"status": "unavailable"}
            continue
        groups = {}
        unmapped = set()
        for row in csv.DictReader(path.open(), delimiter="\t"):
            route = row["candidate"]
            if route not in aliases:
                unmapped.add(route)
                continue
            sdk = aliases[route]
            g = groups.setdefault(sdk, {"routes": set(), "targets": set(), "compiled": False,
                "reproduciblePayload": False, "classicDiagnosticMatch": False,
                "originalModernMatch": False})
            g["routes"].add(route)
            g["targets"].add(row["target"])
            if row["classification"] != "fresh-candidate-object":
                continue
            g["compiled"] |= row["object-vs-native"] in ("identical", "different")
            pair = row["replicas"] == "identical"
            g["reproduciblePayload"] |= pair
            g["classicDiagnosticMatch"] |= pair and row.get("vs-classic") == "identical"
            g["originalModernMatch"] |= pair and row["vs-modern"] == "identical" and row["stage"] in ("original.tbd-unchanged", "classic-original.tbd-unchanged")
        for g in groups.values():
            for key in ("routes", "targets"):
                g[key] = sorted(g[key])
        keys = ("compiled", "reproduciblePayload", "classicDiagnosticMatch", "originalModernMatch")
        result[source] = {"status": "reported", "uniqueObservedCandidates": len(groups),
            "counts": {k: sum(g[k] for g in groups.values()) for k in keys},
            "candidates": groups, "unmappedRows": sorted(unmapped)}
    return {"schemaVersion": 1, "scope": "clean comparison cohorts only; any observed target/stage; aliases grouped by declared candidate; counts overlap; no whole-suite qualification", "sources": result}

if __name__ == "__main__":
    root, plan = Path(sys.argv[1]), Path(sys.argv[2])
    print(json.dumps(summarize(root, json.loads(plan.read_text())["lanes"]), indent=2))
