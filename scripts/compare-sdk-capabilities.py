"""Compare numeric ABI facts only after two same-attempt observations agree."""
import hashlib
import json
import os
from pathlib import Path

from evidence import digest, require

plan = json.loads(Path("capability-plan.json").read_text())["include"]
identity = {k: os.environ[v] for k, v in (("commit","GITHUB_SHA"), ("run","GITHUB_RUN_ID"), ("attempt","GITHUB_RUN_ATTEMPT"))}
policy_path = Path("tests/sdk-capabilities.json")
policy = digest(policy_path)
probes_policy = json.loads(policy_path.read_text())["probes"]
rows = {}
for case in plan:
    sdk, target, replica = (case[k] for k in ("sdk","target","replica"))
    root = Path("results") / f"capabilities-{identity['attempt']}-{sdk}-{target}-{replica}"
    try:
        files = {}
        for line in (root / "SHA256SUMS").read_text().splitlines():
            sha, name = line.split("  ", 1)
            name = name.removeprefix("./")
            require("/" not in name and name not in ("", ".", "..", "SHA256SUMS") and name not in files, "unsafe manifest")
            file = root / name
            require(file.is_file() and not file.is_symlink() and digest(file) == sha, "invalid artifact digest")
            files[name] = sha
        require("outcomes.json" in files and "compiler-environment.txt" in files, "missing evidence")
        require(set(files) == {p.name for p in root.iterdir() if p.name != "SHA256SUMS"}, "unlisted evidence")
        result = json.loads((root / "outcomes.json").read_text())
        require(result["identity"] == identity | {k: case[k] for k in ("sdk","target","replica","stage","triple")}, "wrong evidence identity")
        require(result["policyHash"] == policy, "wrong capability policy")
        require(set(result["probes"]) == set(probes_policy), "incomplete SDK probe coverage")
        for name, probe in result["probes"].items():
            require(type(probe["headers"]) is bool and type(probe["api"]) is bool, "invalid probe status")
            abi = probe["abi"]
            require(abi is None or (isinstance(abi, dict) and set(abi) == set(probes_policy[name]["abi"])
                                    and all(type(value) is int for value in abi.values())), "invalid or incomplete ABI facts")
        result.pop("identity")
        result["environment"] = {k: files[k] for k in ("compiler-environment.txt","compiled.nar","linked.nar") if k in files}
    except (OSError, ValueError, KeyError, TypeError) as exc:
        result = {"error": str(exc)}
    rows.setdefault((sdk, target), {})[replica] = result

report = []
for (sdk, target), replicas in sorted(rows.items()):
    a, b = replicas.get(1, {}), replicas.get(2, {})
    reproduced = bool(a and b and a == b and "error" not in a)
    reference = rows.get(("apple", target), {})
    ref = reference.get(1, {})
    comparable = reproduced and bool(ref and ref == reference.get(2) and "error" not in ref)
    probes = {}
    if comparable:
        for name, result in a["probes"].items():
            native = ref["probes"].get(name, {})
            probes[name] = {**result, "abiMatchesApple": result["abi"] is not None and result["abi"] == native.get("abi")}
    report.append({"sdk": sdk, "target": target, "reproduced": reproduced, "comparable": comparable, "probes": probes, "replicas": replicas, "wholeSdkQualified": False})
Path("capability-report.json").write_text(json.dumps(report, indent=2) + "\n")
for row in report:
    print(row["sdk"], row["target"], "reproduced:", row["reproduced"], "comparable:", row["comparable"])
if not all(r["reproduced"] and r["comparable"] for r in report):
    raise SystemExit("missing or nonreproducible capability evidence")
