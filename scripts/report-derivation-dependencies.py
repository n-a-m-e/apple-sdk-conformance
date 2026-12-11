"""Evaluate real Nix derivation edges for known execution roots; report only."""
import json
import sys
from pathlib import Path

def normalize_graph(raw):
    # Nix 2.33 introduced JSON v4: nested inputs and store-relative keys.
    version = raw.get("version")
    if version is not None and version not in (3, 4):
        raise ValueError(f"Unsupported derivation JSON version: {version}")
    derivations = raw.get("derivations", raw)
    if not isinstance(derivations, dict) or not derivations:
        raise ValueError("Empty or invalid derivation graph")
    def store_path(path):
        if path.startswith("/nix/store/"):
            return path
        if "/" in path:
            raise ValueError(f"Unexpected store path: {path}")
        return "/nix/store/" + path
    result = {}
    for key, value in derivations.items():
        if version == 4:
            inputs = value.get("inputs", {})
            if not isinstance(inputs, dict):
                raise ValueError(f"Invalid v4 inputs: {key}")
            deps = inputs.get("drvs", {})
        else:
            deps = value.get("inputDrvs")
        if not isinstance(deps, dict):
            raise ValueError(f"Missing input derivations: {key}")
        path = store_path(key)
        if path in result:
            raise ValueError(f"Duplicate derivation: {path}")
        result[path] = {"inputDrvs": {store_path(k): v for k, v in deps.items()}}
    return result


def closure(graph, root):
    seen, todo = set(), [root]
    while todo:
        node = todo.pop()
        if node in seen:
            continue
        if node not in graph:
            raise ValueError(f"Missing derivation: {node}")
        seen.add(node)
        deps = graph[node].get("inputDrvs")
        if not isinstance(deps, dict):
            raise ValueError(f"Unrecognized inputDrvs: {node}")
        todo.extend(deps)
    return seen

def select(consumers, before, after, old_graph, new_graph):
    p = {r["attr"]: r["drvPath"] for r in before}
    c = {r["attr"]: r["drvPath"] for r in after}
    changed = {k for k in p.keys() | c.keys() if p.get(k) != c.get(k)}
    result = []
    for row in consumers:
        root = row["root"]
        if root not in p or root not in c:
            raise ValueError(f"Missing root {root}")
        old = closure(old_graph, p[root])
        new = closure(new_graph, c[root])
        # Every changed registered root reachable from either exact graph.
        matched = sorted(k for k in changed if p.get(k) in old or c.get(k) in new)
        result.append(dict(row, affected=old != new or bool(matched),
                           changedRegisteredInputs=matched, previousDerivations=len(old),
                           currentDerivations=len(new), removedDerivations=len(old-new),
                           addedDerivations=len(new-old)))
    return {"schemaVersion":1, "mode":"report-only", "complete":True,
            "retainExistingSelection":True, "consumers":result}

if __name__ == "__main__":
    base = Path(sys.argv[1])
    load = lambda name: json.loads((base/name).read_text())
    try:
        if any((base/f"{x}.status").read_text().strip() != "evaluated" for x in ("previous","current")):
            raise ValueError("Incomplete Nix inventory")
        result = select(load("dependency-consumers.json"), load("previous.json"), load("current.json"),
                        normalize_graph(load("previous-graph.raw.json")), normalize_graph(load("current-graph.raw.json")))
    except (ValueError, OSError, KeyError, TypeError) as exc:
        result = {"schemaVersion":1,"mode":"report-only","complete":False,
                  "retainExistingSelection":True,"reason":str(exc),"consumers":[]}
    print(json.dumps(result,indent=2))
