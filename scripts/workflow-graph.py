"""Generate the actual local workflow/job dependency graph from GitHub Actions YAML."""
import json
import subprocess
import hashlib
from collections import defaultdict
from graphlib import TopologicalSorter
from pathlib import Path
import yaml

root = Path(".github/workflows")
nodes, edges, missing = {}, [], []
steps_by_signature = defaultdict(list)
job_graph = {}
call_graph = {}
for path in sorted(root.glob("*.y*ml")):
    doc = yaml.safe_load(path.read_text())
    if not isinstance(doc, dict) or not isinstance(doc.get("jobs"), dict):
        raise ValueError(f"Invalid workflow: {path}")
    nodes[path.name] = {"jobs": sorted(doc["jobs"]), "name": doc.get("name", path.name)}
    call_graph[path.name] = set()
    for job, config in doc["jobs"].items():
        needs = config.get("needs", [])
        if isinstance(needs, str):
            needs = [needs]
        job_graph[f"{path.name}:{job}"] = {f"{path.name}:{dep}" for dep in needs}
        for index, step in enumerate(config.get("steps", [])):
            signature = json.dumps({k: v for k, v in step.items() if k != "name"}, sort_keys=True, default=str)
            steps_by_signature[signature].append({"workflow": path.name, "job": job, "index": index, "name": step.get("name", step.get("uses", "run"))})
        for dep in needs:
            if dep not in doc["jobs"]:
                missing.append(f"{path.name}:{job} needs {dep}")
            edges.append({"from": f"{path.name}:{dep}", "to": f"{path.name}:{job}", "kind": "needs"})
        uses = config.get("uses", "")
        if isinstance(uses, str) and uses.startswith("./.github/workflows/"):
            target = Path(uses).name
            call_graph[path.name].add(target)
            if not (root / target).is_file():
                missing.append(f"{path.name}:{job} calls {target}")
            edges.append({"from": f"{path.name}:{job}", "to": target, "kind": "workflow_call"})
# Reject job dependency cycles and recursive local workflow calls.
list(TopologicalSorter(job_graph).static_order())
list(TopologicalSorter(call_graph).static_order())
out = Path("inventory")
out.mkdir(exist_ok=True)
(out / "workflow-graph.json").write_text(json.dumps({"workflows": nodes, "edges": edges, "missing": missing}, indent=2) + "\n")
duplicates = [{"sha256": hashlib.sha256(signature.encode()).hexdigest(), "count": len(locations),
               "locations": locations, "kind": "action" if "uses" in json.loads(signature) else "command"}
              for signature, locations in steps_by_signature.items() if len(locations) > 1]
duplicates.sort(key=lambda r: (-r["count"], r["sha256"]))
(out / "workflow-duplication.json").write_text(json.dumps({
    "schemaVersion": 1, "workflowCount": len(nodes),
    "workflowBytes": sum(p.stat().st_size for p in root.glob("*.y*ml")),
    "stepCount": sum(map(len, steps_by_signature.values())),
    "duplicateGroups": len(duplicates),
    "repeatedOccurrences": sum(r["count"] - 1 for r in duplicates),
    "duplicates": duplicates,
    "meaning": "Exact repeated step definitions, not automatically removable code"
}, indent=2) + "\n")
# Track total authored implementation, not just YAML moved into scripts.
tracked = subprocess.check_output(["git", "ls-files", "-z"]).decode().split("\0")
categories = defaultdict(lambda: {"files": 0, "bytes": 0, "lines": 0})
for name in tracked:
    p = Path(name)
    if not name or not p.is_file():
        continue
    category = ("workflow" if name.startswith(".github/workflows/") else
                "composite-action" if name.startswith(".github/actions/") else
                "tests" if name.startswith("tests/") else
                "nix" if p.suffix == ".nix" else
                "scripts" if name.startswith("scripts/") else
                "registry-data" if name.startswith("ci/") and p.suffix in (".json", ".tsv") else
                None)
    if category is not None:
        data = p.read_bytes()
        c = categories[category]
        c["files"] += 1
        c["bytes"] += len(data)
        c["lines"] += len(data.splitlines())
(out / "implementation-size.json").write_text(json.dumps({
    "schemaVersion": 1, "categories": categories,
    "total": {k: sum(c[k] for c in categories.values()) for k in ("files", "bytes", "lines")},
    "meaning": "Tracked authored implementation and registry data; excludes docs, lockfiles and upstream source fetched at runtime"
}, indent=2) + "\n")
# Compact workflow-level call graph; JSON also contains every local needs edge.
ids = {name: f"w{i}" for i, name in enumerate(nodes)}
lines = ["flowchart TD"] + [f'  {ident}["{name}"]' for name, ident in ids.items()]
calls = sorted({(e["from"].split(":")[0], e["to"]) for e in edges if e["kind"] == "workflow_call"})
lines += [f"  {ids[a]} --> {ids[b]}" for a, b in calls if b in ids]
(out / "workflow-graph.mmd").write_text("\n".join(lines) + "\n")
print(f"{len(nodes)} workflows; {len(edges)} dependency edges; {len(missing)} unresolved local references")
if missing:
    raise SystemExit("\n".join(missing))
