"""Common read-only comparison observation schema; original reports remain authoritative."""
import csv
import json
import sys
from pathlib import Path

def normalize(source, run, kind, path):
    with path.open(newline="") as stream:
        reader = csv.DictReader(stream, delimiter="\t")
        if kind == "fresh-comparison":
            keys = ("target", "candidate", "stage", "classification")
            fields = ("replicas", "vs-modern")
        elif kind == "relink-diagnostic":
            keys = ("tool", "target", "sdk", "classification", "variant")
            fields = ("reproducible", "vs-native-modern", "vs-native-classic")
        else:
            raise ValueError(kind)
        if not set(keys + fields) <= set(reader.fieldnames or []):
            raise ValueError(f"Unrecognized comparison report: {path}")
        seen = set()
        for row in reader:
            key = tuple(row[k] for k in keys)
            if key in seen or None in row or any(v is None for v in row.values()):
                raise ValueError(f"Duplicate or malformed comparison row: {path}: {key}")
            seen.add(key)
            fresh = kind == "fresh-comparison"
            yield {
                "schemaVersion": 1, "source": source, "run": run, "report": str(path),
                "kind": kind, "target": row["target"],
                "candidate": row["candidate" if fresh else "sdk"],
                "stage": row["stage" if fresh else "variant"],
                "tool": row.get("tool"), "classification": row["classification"],
                "replicas": row["replicas" if fresh else "reproducible"],
                "vsModern": row["vs-modern" if fresh else "vs-native-modern"],
                "vsClassic": row.get("vs-classic" if fresh else "vs-native-classic", "not-comparable"),
                "original": row, "qualification": False,
            }

# Same observation schema, distinct diagnostic provenance. Never promote
# a UUID test or relink (especially synthetic metadata) to a fresh app gate.
json_reports = {
    "mold-uuid-controls": ("uuid-signed-salt.json","uuid-output-kinds.json","uuid-debug-candidate.json","uuid-multimeg-candidate.json"),
    "mold-executable": ("handmade-mold-content-uuid.json",),
    "mold-synthetic-executable": ("handmade-mold-content-uuid.json",),
    "metadata-route-executable": ("metadata-route-comparison.json",),
}
def normalize_json(source,run,kind,path):
    for row in json.loads(path.read_text()):
        synthetic=kind=="mold-synthetic-executable"
        if synthetic:
            assert row["classification"]=="synthetic-tool-identity-diagnostic-only"
        exact=row.get("strictEqual")
        yield {"schemaVersion":1,"source":source,"run":run,"report":str(path),
               "kind":kind,"target":row.get("lane",row.get("arch")),
               "candidate":row.get("origin"),"stage":row.get("mode"),
               "tool":row.get("route","rust-mold"),
               "classification":"synthetic-tool-identity-diagnostic-only" if synthetic else "linker-only-diagnostic",
               "replicas":("identical" if row.get("replicasEqual") else "not-established"),
               "vsModern":("identical" if exact else "different" if exact is False else "not-comparable") if kind in ("mold-executable","mold-synthetic-executable") else "not-comparable",
               "vsClassic":("identical" if exact else "different" if exact is False else "not-comparable") if row.get("route")=="classic" else "not-comparable",
               "uuidVerified":row.get("uuidVerified"),
               "original":row,"qualification":False}

def main():
    base = Path(sys.argv[1])
    coverage = list(csv.DictReader((base/"coverage.tsv").open(), delimiter="\t"))
    observations, sources = [], []
    for row in coverage:
        kind, source, run = row["schema"], row["source"], row["run"]
        if kind not in ("fresh-comparison", "relink-diagnostic") and kind not in json_reports:
            continue
        root = base/"raw"/source
        files = [p for name in json_reports[kind] for p in sorted(root.rglob(name))] if kind in json_reports else sorted(root.rglob("report.tsv" if kind=="fresh-comparison" else "results.tsv"))
        count = 0
        if row["status"] == "reported":
            for path in files:
                rows = list((normalize_json if kind in json_reports else normalize)(source,run,kind,path))
                observations.extend(rows)
                count += len(rows)
        sources.append({"source":source,"run":run,"coverage":row["status"],"observations":count})
    result = {"schemaVersion":1,"scope":"historical diagnostic observations, not qualification","sources":sources,"observations":observations}
    (base/"comparison-observations.json").write_text(json.dumps(result,indent=2)+"\n")
    print(f"Normalized {len(observations)} observations from {len(sources)} registered sources; no new qualification.")

if __name__ == "__main__":
    main()
