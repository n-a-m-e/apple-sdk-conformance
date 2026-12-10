"""Generate the actual local workflow/job dependency graph from GitHub Actions YAML."""
import json
from pathlib import Path
import yaml

root = Path(".github/workflows")
nodes, edges, missing = {}, [], []
for path in sorted(root.glob("*.y*ml")):
    doc = yaml.safe_load(path.read_text())
    if not isinstance(doc, dict) or not isinstance(doc.get("jobs"), dict):
        raise ValueError(f"Invalid workflow: {path}")
    nodes[path.name] = {"jobs": sorted(doc["jobs"]), "name": doc.get("name", path.name)}
    for job, config in doc["jobs"].items():
        needs = config.get("needs", [])
        if isinstance(needs, str):
            needs = [needs]
        for dep in needs:
            if dep not in doc["jobs"]:
                missing.append(f"{path.name}:{job} needs {dep}")
            edges.append({"from": f"{path.name}:{dep}", "to": f"{path.name}:{job}", "kind": "needs"})
        uses = config.get("uses", "")
        if isinstance(uses, str) and uses.startswith("./.github/workflows/"):
            target = Path(uses).name
            if not (root / target).is_file():
                missing.append(f"{path.name}:{job} calls {target}")
            edges.append({"from": f"{path.name}:{job}", "to": target, "kind": "workflow_call"})
out = Path("inventory")
out.mkdir(exist_ok=True)
(out / "workflow-graph.json").write_text(json.dumps({"workflows": nodes, "edges": edges, "missing": missing}, indent=2) + "\n")
# Compact workflow-level call graph; JSON also contains every local needs edge.
ids = {name: f"w{i}" for i, name in enumerate(nodes)}
lines = ["flowchart TD"] + [f'  {ident}["{name}"]' for name, ident in ids.items()]
calls = sorted({(e["from"].split(":")[0], e["to"]) for e in edges if e["kind"] == "workflow_call"})
lines += [f"  {ids[a]} --> {ids[b]}" for a, b in calls if b in ids]
(out / "workflow-graph.mmd").write_text("\n".join(lines) + "\n")
print(f"{len(nodes)} workflows; {len(edges)} dependency edges; {len(missing)} unresolved local references")
if missing:
    raise SystemExit("\n".join(missing))
