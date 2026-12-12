"""Current-attempt plan/evidence verification; no historical imports."""
import csv
import hashlib
import json
import os
from pathlib import Path
import subprocess
import shutil
import tarfile
import tempfile

from evidence import read_json, digest, require, safe_read as read_worker_evidence
from junit_report import write_junit

def equal(a, b):
    rc = subprocess.run(["cmp", "-s", str(a), str(b)]).returncode
    require(rc in (0, 1), f"cmp failed: {rc}")
    return rc == 0

plan = read_json(Path("plan.json"))
identity = read_json(Path("run.json"))
require(identity == {"commit": os.environ["GITHUB_SHA"], "run": os.environ["GITHUB_RUN_ID"],
                     "attempt": os.environ["GITHUB_RUN_ATTEMPT"], "plan": digest(Path("plan.json"))},
        "resolved plan belongs to another run attempt")
contract = read_json(Path("tests/mandatory.json"))
expectations = read_json(Path("tests/expectations.json"))["expectations"]
qualification_contract = read_json(Path("tests/qualification.json"))
applications = plan["cases"]
shards = {case: s["id"] for s in plan["shards"] for case in s["caseIds"]}
require(plan["schema"] == 3, "invalid resolved plan schema")
require(len(shards) == len(applications) + len(plan["regressionCases"]), "duplicate or missing planned cases")

def safe_read(case, replica):
    root = Path("results") / f'shard-{identity["attempt"]}-{shards[case["id"]]}-{replica}' / f'result-{case["id"]}-{replica}'
    return read_worker_evidence(root, case, replica, identity)

def application(case, replica):
    data, outcome = safe_read(case, replica)
    if not data:
        return None, outcome
    root, m = data["root"], data["manifest"]
    try:
        if data["exit"] != 0:
            stage = (root / "failure-stage.txt").read_text().strip() if "failure-stage.txt" in m else "unknown"
            return None, {"status": "build-failed", "stage": stage, "exit": data["exit"]}
        required = {"status.txt", "main.o", "executable", "payload.tar", "source.sha256", "compiler.sha256", "linker.sha256",
                    "sdk.json", "linker.json", "compiler-definition.json", "profile.json", "host.txt", "compiler.txt", "linker-version.txt", "app.json", "macho.txt", "switches.json"}
        required |= {"xcode.txt", "sdk-build.txt"} if case["sdk"] == "apple" else {"sdk-original.hash", "sdk-compiled.hash", "sdk-linked.hash"}
        if case["alignment"] == "aligned":
            required |= {"aligned-stub.sha256"}
        if case["bundle"]:
            required.add("bundle-inputs.json")
        require(required <= m.keys(), "incomplete successful evidence")
        require(read_json(root / "app.json") == case["appDefinition"], "wrong application definition")
        require(read_json(root / "switches.json") == case["runtime"], "wrong linker runtime switches")
        require((root / "status.txt").read_text().strip() == "complete", "missing completion")
        with tarfile.open(root / "payload.tar") as tar:
            app = read_json(root / "app.json")
            leaf = app["leaf"]
            executable = leaf
            expected = {leaf}
            if case["bundle"]:
                name = app["bundleName"]
                executable = name + "/" + leaf
                expected = {name, executable}
                inputs = read_json(root / "bundle-inputs.json")
                require(set(inputs) == {"Info.plist"} | {r["destination"] for r in app.get("resources", [])}, "wrong bundle input names")
                for relative, checksum in inputs.items():
                    member = name + "/" + relative
                    require(tar.getmember(member).isfile(), "invalid bundle input")
                    require(hashlib.sha256(tar.extractfile(member).read()).hexdigest() == checksum, "bundle input checksum mismatch")
                    expected.add(member)
                    for parent in Path(member).parents:
                        if str(parent) != ".":
                            require(tar.getmember(str(parent)).isdir(), "invalid bundle directory")
                            expected.add(str(parent))
            require(set(tar.getnames()) == expected and len(tar.getnames()) == len(expected), "wrong payload members")
            require(tar.getmember(executable).isfile(), "nonregular executable")
            require(tar.extractfile(executable).read() == (root / "executable").read_bytes(), "payload/executable mismatch")
        # Inspect the actual retained executable independently with upstream LLVM,
        # rather than trusting the worker's text or implementing a Mach-O parser.
        with tempfile.TemporaryDirectory() as temp:
            headers = Path(temp) / "macho.txt"
            with headers.open("w") as stream:
                subprocess.run(["llvm-objdump", "--macho", "--private-headers", str(root / "executable")],
                               stdout=stream, check=True, timeout=30)
            subprocess.run(["bash", "scripts/check-unsigned-macho.sh", case["triple"], str(headers), "arch"],
                           check=True, timeout=30)
        provenance = {n: m[n] for n in required - {"status.txt", "main.o", "executable", "payload.tar", "macho.txt"}}
        return {"root": str(root), "manifest": m, "provenance": provenance}, {"status": "complete", "sha256": m["payload.tar"]}
    except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, subprocess.SubprocessError) as exc:
        return None, {"status": "invalid", "detail": str(exc)}

def exact(a, b, key):
    return a["manifest"][key] == b["manifest"][key] and equal(Path(a["root"]) / key, Path(b["root"]) / key)

observed = {}
for c in applications:
    (a, ra), (b, rb) = [application(c, r) for r in (1, 2)]
    byte_equal = bool(a and b and all(exact(a, b, k) for k in ("main.o", "executable", "payload.tar")))
    provenance_equal = bool(a and b and a["provenance"] == b["provenance"])
    state = ("incomplete" if not (a and b) else "nonreproducible" if not byte_equal else
             "equal-bytes-different-environment" if not provenance_equal else "reproduced")
    if ra["status"] == rb["status"] == "build-failed":
        state = "repeated-failure" if (ra["stage"], ra["exit"]) == (rb["stage"], rb["exit"]) else "different-failures"
    elif {ra["status"], rb["status"]} == {"complete", "build-failed"}:
        state = "intermittent-outcome"
    observed[c["id"]] = {"case": c, "replicas": [ra, rb], "state": state, "independentEqual": byte_equal and provenance_equal,
                         "bytesEqual": byte_equal, "environmentEqual": provenance_equal, "first": a, "second": b}

report = Path("report")
report.mkdir(exist_ok=True)
diagnostic_pairs = []

def diagnostic_pair(kind, control, candidate):
    diagnostic_pairs.append({
        "kind": kind,
        **{side: {"root": item["root"], "sha256": item["manifest"]["payload.tar"]}
           for side, item in (("control", control), ("candidate", candidate))}
    })

for c in applications:
    row, ref = observed[c["id"]], observed[c["ref"]]
    a, b = row["first"], ref["first"]
    compared = row["independentEqual"] and ref["independentEqual"] and a["manifest"]["source.sha256"] == b["manifest"]["source.sha256"] and a["manifest"]["profile.json"] == b["manifest"]["profile.json"]
    row["referenceComparable"] = compared
    for key, field in (("main.o", "objectEqual"), ("executable", "executableEqual"), ("payload.tar", "payloadEqual")):
        row[field] = exact(a, b, key) if compared else None
    row["officialEquality"] = bool(not c["reference"] and compared and row["payloadEqual"] and not c.get("patched", False) and c["identity"] == "genuine" and c["sdkStage"] == "original" and c["alignment"] == "original" and c["bundle"] and c["ref"].endswith("apple-modern-original"))
    row["classification"] = "experimental-patch-diagnostic" if c.get("patched", False) else "synthetic-identity-diagnostic" if c["identity"] == "synthetic" else "metadata-aligned-diagnostic" if c["alignment"] == "aligned" else "retargeted-sdk-diagnostic" if c["sdkStage"] == "retargeted" else "original-input"
    row["runtime"] = "not-tested"
    row["expectations"] = [e for e in expectations if e.get("case") == c["id"]]
    if compared and not row["payloadEqual"]:
        diagnostic_pair("native-reference", b, a)

comparisons = []
for pair in plan.get("comparisons", []):
    candidate, control = observed[pair["candidate"]], observed[pair["control"]]
    a, b = candidate["first"], control["first"]
    comparable = bool(candidate["independentEqual"] and control["independentEqual"]
                      and a["manifest"]["source.sha256"] == b["manifest"]["source.sha256"]
                      and a["manifest"]["profile.json"] == b["manifest"]["profile.json"]
                      and all(candidate["case"][key] == control["case"][key] for key in ("app", "target", "sdk", "compiler", "alignment"))
                      and a["manifest"]["compiler.sha256"] == b["manifest"]["compiler.sha256"]
                      and all(a["manifest"][key] == b["manifest"][key] for key in ("sdk-original.hash", "sdk-compiled.hash", "sdk-linked.hash"))
                      and a["manifest"].get("aligned-stub.sha256") == b["manifest"].get("aligned-stub.sha256"))
    result = dict(pair, comparable=comparable)
    for key, field in (("main.o", "objectEqual"), ("executable", "executableEqual"), ("payload.tar", "payloadEqual")):
        result[field] = exact(a, b, key) if comparable else None
    result["candidateMatchesApple"] = candidate["payloadEqual"]
    result["controlMatchesApple"] = control["payloadEqual"]
    if comparable and not result["payloadEqual"]:
        diagnostic_pair("focused-control", b, a)
    comparisons.append(result)

def regression(case, replica):
    data, outcome = safe_read(case, replica)
    if not data:
        return outcome
    root, m = data["root"], data["manifest"]
    try:
        if not ({"lit.exit", "discovered.txt", "source.json", "linker.sha256", "upstream-source.json", "upstream-source.nar", "switches.json", "linker.json"} | {f"lit-{i}.{suffix}" for i in range(1, case["numShards"] + 1) for suffix in ("json", "xml", "exit")}) <= m.keys():
            return {"status": "build-failed", "exit": data["exit"]} if data["exit"] else {"status": "invalid", "detail": "missing lit evidence"}
        require(read_json(root / "switches.json") == case["runtime"], "wrong linker runtime switches")
        suite = read_json(root / "source.json")
        require(suite == case["source"], "wrong suite")
        source = read_json(root / "upstream-source.json")
        nar = (root / "upstream-source.nar").read_text().strip()
        require(nar == source["hash"] and nar.startswith("sha256-"), "invalid upstream source identity")
        if case["configuration"] == "upstream":
            require({"cmake-site.log", "lit.site.cfg.py"} <= m.keys(), "missing generated upstream site")
        compiler_suite = case["suite"] == "compiler-suite"
        prefix = ("test-suite :: " if compiler_suite else
                  ("lld" if case["configuration"] == "upstream" else "LLVM upstream Mach-O regression") + " :: MachO/")
        build = {}
        if compiler_suite:
            require({"artifacts.json", "sdk.nar", "tools.sha256", "lit-source.json", "toolchain.cmake"} <= m.keys(), "incomplete compiler-suite evidence")
            require(read_json(root / "lit-source.json")["hash"].startswith("sha256-"), "invalid lit source hash")
            artifacts = read_json(root / "artifacts.json")
            require(isinstance(artifacts, list) and artifacts, "empty CMake artifact inventory")
            paths = [a["path"] for a in artifacts]
            names = [a["name"] for a in artifacts]
            require(len(set(names)) == len(names) and len(set(paths)) == len(paths), "duplicate CMake artifact")
            require(all(p.startswith(case["subdirectory"] + "/") and not Path(p).is_absolute()
                        and ".." not in Path(p).parts and Path(p).as_posix() == p for p in paths), "unsafe artifact path")
            expected_files = {"executables/" + p for p in paths}
            require(expected_files == {p for p in m if p.startswith("executables/")}, "wrong retained executable inventory")
            with tempfile.TemporaryDirectory() as temp:
                headers = Path(temp) / "macho.txt"
                for path in paths:
                    with headers.open("w") as stream:
                        subprocess.run(["llvm-objdump", "--macho", "--private-headers", str(root / "executables" / path)],
                                       stdout=stream, check=True, timeout=30)
                    subprocess.run(["bash", "scripts/check-unsigned-macho.sh", case["triple"], str(headers), "arch"],
                                   check=True, timeout=30)
            build = {"executables": {p: m["executables/" + p] for p in paths},
                     "artifactInventory": m["artifacts.json"], "sdk": m["sdk.nar"], "tools": m["tools.sha256"],
                     "litSource": read_json(root / "lit-source.json")["hash"], "toolchain": m["toolchain.cmake"]}
        inventory = (root / "discovered.txt").read_text().splitlines()
        require(inventory and inventory[0] == "-- Available Tests --", "invalid native lit inventory")
        names = [line.strip() for line in inventory[1:] if line.strip()]
        require(names and all(name.startswith(prefix) for name in names), "unexpected discovered suite")
        discovered = {name.removeprefix(prefix) for name in names}
        require(len(discovered) == len(names), "duplicate discovered test")
        require(case["numShards"] <= len(discovered), "too many shards for discovered tests")
        if compiler_suite:
            require(discovered == {p + ".test" for p in paths}, "CMake artifacts and lit inventory disagree")
        elif not case["discover"]:
            require(discovered == set(case["tests"]), "wrong explicit lit inventory")
        tests = {}
        codes = []
        for shard in range(1, case["numShards"] + 1):
            code = int((root / f"lit-{shard}.exit").read_text())
            shard_tests = read_json(root / f"lit-{shard}.json")["tests"]
            require(shard_tests and code in (0, 1), "incomplete or failed lit invocation")
            require(code == int(any(t["code"] in {"FAIL", "XPASS", "UNRESOLVED", "TIMEOUT"} for t in shard_tests)),
                    "native lit result/exit disagreement")
            codes.append(code)
            for t in shard_tests:
                require(t["name"].startswith(prefix), "unexpected upstream suite name")
                name = t["name"].removeprefix(prefix)
                require(name not in tests, "duplicate test across shards")
                require(t["code"] in {"PASS", "FLAKYPASS", "XFAIL", "XPASS", "FAIL", "UNSUPPORTED", "UNRESOLVED", "TIMEOUT"}, "unknown lit result")
                tests[name] = t["code"]
        require(set(tests) == discovered, "incomplete discovered lit suite")
        rc = int((root / "lit.exit").read_text())
        require(rc == data["exit"] == int(any(codes)), "lit exit mismatch")
        # Retain native reports unchanged; only the cross-replica gate is ours.
        native = report / "upstream" / case["id"] / str(replica)
        native.mkdir(parents=True, exist_ok=True)
        for shard in range(1, case["numShards"] + 1):
            for suffix in ("json", "xml"):
                filename = f"lit-{shard}.{suffix}"
                shutil.copyfile(root / filename, native / filename)
        return {"status": "complete", "tests": tests, "exit": rc, "linker": m["linker.sha256"],
                "source": m["upstream-source.nar"], "switches": m["switches.json"], "definition": m["linker.json"], **build}
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.SubprocessError) as exc:
        return {"status": "invalid", "detail": str(exc)}

regressions = []
for case in plan["regressionCases"]:
    outcomes = [regression(case, r) for r in (1, 2)]
    reproduced = all(r["status"] == "complete" for r in outcomes) and outcomes[0] == outcomes[1]
    if reproduced and case["suite"] == "compiler-suite":
        roots = [safe_read(case, r)[0]["root"] for r in (1, 2)]
        reproduced = all(equal(roots[0] / "executables" / p, roots[1] / "executables" / p)
                         for p in outcomes[0]["executables"])
    regressions.append({"case": case, "replicas": outcomes,
                        "reproduced": reproduced,
                        "qualification": False})
all_rows = list(observed.values()) + regressions
# Expectations are exact case/test/outcome records, not blanket suppression.
# Unknown, expired or unexpected-pass rules fail the expectation gate.
from datetime import date
rules = {}
for rule in expectations:
    require(set(rule) == {"case", "test", "expected", "issue", "expires"}, "invalid expectation fields")
    require(rule["expected"] in ("FAIL", "UNSUPPORTED", "UNRESOLVED", "TIMEOUT", "XFAIL", "FLAKYPASS", "repeated-failure"), "unsupported expectation")
    require(isinstance(rule["issue"], str) and bool(rule["issue"]), "expectation needs issue")
    require(date.fromisoformat(rule["expires"]) >= date.today(), "expired expectation")
    key = (rule["case"], rule["test"])
    require(key not in rules, "duplicate expectation")
    rules[key] = rule
# Validate the targets against the archived plan. Non-selected rules are dormant.
known = {r["case"]["id"]: r for r in all_rows}
violations = []
for (case_id, test), rule in rules.items():
    if case_id not in known:
        continue
    row = known[case_id]
    if test is None:
        require(case_id in observed and rule["expected"] == "repeated-failure", "invalid application expectation")
        actual = [row["state"]] * 2
    else:
        require(case_id not in observed and rule["expected"] != "repeated-failure", "invalid lit expectation")
        if not row["case"]["discover"] and test not in row["case"]["tests"]:
            continue
        actual = [r.get("tests", {}).get(test) for r in row["replicas"]]
    if actual != [rule["expected"]] * 2:
        violations.append({"case": case_id, "test": test, "expected": rule["expected"], "actual": actual})
for row in observed.values():
    case = row["case"]
    complete = [r["status"] == "complete" for r in row["replicas"]]
    source_pass = all(r["status"] == "complete" or (r["status"] == "build-failed" and r.get("stage") in ("linker", "alignment", "link", "package")) for r in row["replicas"])
    link_pass = all(complete)
    row["qualification"] = {"source": source_pass, "link": link_pass, "reproducible": row["independentEqual"],
                            "appleEquivalent": row["officialEquality"], "runtime": None}
    row["expectedFailure"] = row["state"] == "repeated-failure" and (case["id"], None) in rules
for row in regressions:
    tests = row["case"]["tests"] or []
    row["qualification"] = bool(row["case"]["configuration"] == "standalone" and not row["case"]["discover"] and row["reproduced"] and all(r["tests"][t] == "PASS" for r in row["replicas"] for t in tests)
                                and set(tests) == set(row["case"]["source"]["tests"])
                                and set(qualification_contract["mandatoryRegressionTests"]) <= set(tests))
    row["unexpectedFailures"] = [{"test": t, "actual": outcome} for r in row["replicas"] for t, outcome in r.get("tests", {}).items()
                                 if outcome != "PASS" and ((row["case"]["id"], t) not in rules or rules[(row["case"]["id"], t)]["expected"] != outcome)]
    violations.extend({"case": row["case"]["id"], **failure} for failure in row["unexpectedFailures"])
expectations_ok = not violations

measured = {r["case"]["id"]: all(o["status"] in ("complete", "build-failed") for o in r["replicas"]) for r in observed.values()}
# A regression measurement requires a complete, reproduced native test inventory.
measured.update({r["case"]["id"]: r["reproduced"] for r in regressions})
mandatory_complete = all(measured.get(id, False) for id in plan["mandatory"])
references_reproduced = all(r["independentEqual"] for r in observed.values() if r["case"]["reference"])
summary = {"plan": plan, "identity": identity, "contract": contract, "observations": list(observed.values()),
           "upstreamRegressions": regressions, "comparisons": comparisons, "qualificationContract": qualification_contract,
           "expectationsSatisfied": expectations_ok, "expectationViolations": violations, "allSelectedMeasured": all(measured.values()), "mandatoryMeasured": mandatory_complete,
           "referencesReproduced": references_reproduced, "wholeSdkQualified": False}
(report / "results.json").write_text(json.dumps(summary, indent=2) + "\n")
(report / "diagnostic-pairs.json").write_text(json.dumps({"identity": identity, "pairs": diagnostic_pairs}, indent=2) + "\n")
with (report / "results.tsv").open("w") as stream:
    w = csv.writer(stream, delimiter="\t")
    w.writerow(["case", "classification", "state", "replicas", "independentEqual", "objectEqual", "executableEqual", "payloadEqual", "officialEquality", "runtime"])
    for id, row in observed.items():
        w.writerow([id, row["classification"], row["state"], ",".join(r["status"] for r in row["replicas"]),
                    *[row[k] for k in ("independentEqual", "objectEqual", "executableEqual", "payloadEqual", "officialEquality", "runtime")]])
lines = ["# Fresh conformance", "", f"Scope: {plan['scope']}; applications: {len(applications)}; regressions: {len(regressions)}",
         f"Mandatory measured: {mandatory_complete}; all selected measured: {all(measured.values())}; references reproduced: {references_reproduced}",
         "", "| Case | State | Complete payload equality |", "|---|---|---|"]
for id, row in observed.items():
    lines.append(f"| {id} | {row['state']} | {row['payloadEqual']} |")
(report / "summary.md").write_text("\n".join(lines) + "\n")
write_junit(report / "junit.xml", observed, regressions, violations)
if not mandatory_complete or not all(measured.values()) or not references_reproduced or not expectations_ok:
    raise SystemExit("Fresh evidence, native reference or expectation gate failed; inspect the report.")
