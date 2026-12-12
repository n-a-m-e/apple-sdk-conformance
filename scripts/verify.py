"""Current-attempt plan/evidence verification; no historical imports."""
import hashlib
import json
import os
import plistlib
from pathlib import Path
import subprocess
import tarfile
import tempfile

from evidence import (read_json, digest, require, equal, product_matches, all_matches,
                      safe_read as read_worker_evidence, completed_products, source_identity, equality_groups, outcome_matches)

def inspect_unsigned(executable, triple, mode="arch"):
    # Independently inspect original bytes using the same native assertion file.
    with tempfile.TemporaryDirectory() as temp:
        headers = Path(temp) / "macho.txt"
        with headers.open("w") as stream:
            subprocess.run(["llvm-objdump", "--macho", "--private-headers", str(executable)],
                           stdout=stream, check=True, timeout=30)
        subprocess.run(["bash", "scripts/check-unsigned-macho.sh", triple, str(headers), mode],
                       check=True, timeout=30)

# Recognize the standard Mach-O/fat magic bytes only; LLVM parses all slices.
# Never extract an untrusted archive path onto disk.
def inspect_bundle_members(tar, main):
    magic = {bytes.fromhex(x) for x in (
        "feedface", "cefaedfe", "feedfacf", "cffaedfe",
        "cafebabe", "bebafeca", "cafebabf", "bfbafeca")}
    with tempfile.TemporaryDirectory() as temp:
        for member in tar.getmembers():
            if not member.isfile() or member.name == main:
                continue
            with tar.extractfile(member) as stream:
                prefix = stream.read(4)
                if prefix not in magic:
                    continue
                binary = Path(temp) / "member"
                with binary.open("wb") as dest:
                    dest.write(prefix)
                    import shutil
                    shutil.copyfileobj(stream, dest)
                headers = subprocess.check_output(
                    ["llvm-objdump", "--macho", "--arch=all", "--private-headers", str(binary)],
                    text=True, timeout=30)
                require(headers.strip() and "LC_CODE_SIGNATURE" not in headers,
                        f"signed or unreadable embedded Mach-O: {member.name}")


plan = read_json(Path("plan.json"))
identity = read_json(Path("run.json"))
require(identity == {"commit": os.environ["GITHUB_SHA"], "run": os.environ["GITHUB_RUN_ID"],
                     "attempt": os.environ["GITHUB_RUN_ATTEMPT"], "plan": digest(Path("plan.json"))},
        "resolved plan belongs to another run attempt")
applications = plan["cases"]
require(plan["schema"] == 7, "invalid resolved plan schema")
planned_ids = [c["id"] for c in applications + plan["regressionCases"]]
assigned_ids = [case for s in plan["shards"] for case in s["caseIds"]]
require(len(set(planned_ids)) == len(planned_ids) and sorted(assigned_ids) == sorted(planned_ids),
        "duplicate or missing planned cases")
shards = {case: s["id"] for s in plan["shards"] for case in s["caseIds"]}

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
            result = {"status": "build-failed" if stage in {"compile", "link", "build", "package"} else "unavailable",
                      "stage": stage, "exit": data["exit"]}
            if case.get("official") or case.get("appDefinition", {}).get("kind") == "xcode-project":
                if stage == "package" and "executable" in m:
                    return official_application(case, root, m, result)
                return None, result
            products = completed_products(stage)
            if not products:
                return None, result
            # Only products from completed stages are eligible; a compiler or
            # linker may leave a truncated file when its command fails.
            required = {"source.sha256", "compiler.sha256", "host.txt", "compile-command.txt"}
            required |= {"xcode.txt", "sdk-build.txt"} if case["sdk"] == "apple" else {"sdk.nar"}
            require(required | set(products) <= m.keys(), "missing partial build evidence")
            source_identity(root, m, case["appDefinition"])
            for key in products:
                inspect_unsigned(root / key, case["triple"], "object" if key == "main.o" else "arch")
            if "executable" in products:
                require({"linker.sha256", "switches.json", "link-command.txt"} <= m.keys(), "missing link evidence")
                require(read_json(root / "switches.json") == case["runtime"], "wrong linker runtime switches")
            # Do not expose files from incomplete stages as comparable products.
            manifest = {k: v for k, v in m.items() if k not in {"main.o", "executable", "payload.tar"} or k in products}
            result["sha256"] = {k: m[k] for k in products}
            return {"root": str(root), "manifest": manifest, "provenance": None}, result
        if case.get("official") or case.get("appDefinition", {}).get("kind") == "xcode-project":
            return official_application(case, root, m)
        required = {"status.txt", "main.o", "executable", "payload.tar", "source.sha256", "compiler.sha256", "linker.sha256",
                    "host.txt", "compiler.txt", "linker-version.txt", "compile-command.txt", "link-command.txt", "switches.json"}
        required |= {"xcode.txt", "sdk-build.txt"} if case["sdk"] == "apple" else {"sdk.nar"}
        if case["bundle"]:
            required.add("bundle-inputs.json")
        require(required <= m.keys(), "incomplete successful evidence")
        source = source_identity(root, m, case["appDefinition"])
        require(read_json(root / "switches.json") == case["runtime"], "wrong linker runtime switches")
        require((root / "status.txt").read_text().strip() == "complete", "missing completion")
        with tarfile.open(root / "payload.tar") as tar:
            app = case["appDefinition"]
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
        inspect_unsigned(root / "main.o", case["triple"], "object")
        inspect_unsigned(root / "executable", case["triple"])
        provenance = {n: m[n] for n in required - {"status.txt", "main.o", "executable", "payload.tar", "host.txt"}}
        if source is not None:
            provenance["source"] = source
        return {"root": str(root), "manifest": m, "provenance": provenance}, {"status": "complete", "exit": 0, "sha256": {k: m[k] for k in ("main.o", "executable", "payload.tar")}}
    except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, plistlib.InvalidFileException, AttributeError, IndexError, subprocess.SubprocessError) as exc:
        return None, {"status": "invalid", "detail": str(exc)}

def official_application(case, root, m, failure=None):
    required = {"source.json", "toolchain.txt", "host.txt", "dependencies.sha256", "executable"}
    require(required <= m.keys(), "incomplete native application evidence")
    source = read_json(root / "source.json")
    project = case.get("appDefinition", {}).get("kind") == "xcode-project"
    if project:
        require("build-command.txt" in m, "missing project command")
        source_identity(root, m, case["appDefinition"])
    expected_source = case["appDefinition"]["sourceNarHash"] if project else case["source"]["narHash"]
    require(source["hash"] == expected_source, "wrong application source")
    if case.get("adapter") in {"padmint", "day"}:
        require("source-commit.txt" in m and (root / "source-commit.txt").read_text().strip() == case["source"]["rev"],
                "wrong upstream Git commit")
    inspect_unsigned(root / "executable", case["triple"])
    provenance = {"source": source["hash"], **{n: m[n] for n in ("toolchain.txt", "dependencies.sha256")}}
    # A successful upstream build can leave a valid executable even if the
    # subsequent package or its independent verification fails.
    valid = {"executable": m["executable"]}
    if failure is not None:
        failure["sha256"] = valid
        return {"root": str(root), "manifest": valid, "provenance": provenance}, failure
    try:
        validate_application_payload(case, root)
        require(set(case["products"]) <= m.keys(), "missing declared original product")
        valid.update({k: m[k] for k in case["products"]})
        outcome = {"status": "complete", "exit": 0, "sha256": valid}
    except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, plistlib.InvalidFileException,
            AttributeError, IndexError, subprocess.SubprocessError) as exc:
        outcome = {"status": "invalid", "detail": str(exc), "sha256": valid}
    return {"root": str(root), "manifest": (m if outcome["status"] == "complete" else valid),
            "provenance": provenance}, outcome


def validate_application_payload(case, root):
    with tarfile.open(root / "payload.tar") as tar:
        names = tar.getnames()
        require(names and len(set(names)) == len(names), "duplicate or empty payload")
        app = Path(names[0]).parts[0]
        require(app.endswith(".app") and all(not Path(n).is_absolute() and ".." not in Path(n).parts
                and Path(n).parts[0] == app for n in names), "invalid application archive")
        plist = plistlib.loads(tar.extractfile(app + "/Info.plist").read())
        leaf = plist["CFBundleExecutable"]
        require(isinstance(leaf, str) and Path(leaf).name == leaf, "invalid executable name")
        if case.get("appDefinition", {}).get("kind") == "xcode-project":
            require(leaf == case["leaf"], "wrong declared executable name")
        member = tar.getmember(app + "/" + leaf)
        require(member.isfile() and tar.extractfile(member).read() == (root / "executable").read_bytes(),
                "payload/executable mismatch")
        require(not any("_CodeSignature" in Path(n).parts or Path(n).name == "embedded.mobileprovision" for n in names),
                "signed application payload")
        inspect_bundle_members(tar, app + "/" + leaf)



observed = {}
for c in applications:
    (a, ra), (b, rb) = [application(c, r) for r in (1, 2)]
    products = c["products"]
    byte_matches = product_matches(a, b, products)
    provenance_equal = (a["provenance"] == b["provenance"]
                        if a and b and a["provenance"] is not None and b["provenance"] is not None else None)
    observed[c["id"]] = {"case": c, "replicas": [ra, rb], "outcomeMatches": outcome_matches(ra, rb), "independentMatches": byte_matches,
                         "inputsEqual": provenance_equal,
                         "hostEqual": (a["manifest"].get("host.txt") == b["manifest"].get("host.txt")
                                       if a and b and "host.txt" in a["manifest"] and "host.txt" in b["manifest"] else None),
                         "reproducible": all_matches([provenance_equal, *byte_matches.values()]),
                         "first": a, "second": b}

report = Path("report")
report.mkdir(exist_ok=True)
for c in applications:
    row, ref = observed[c["id"]], observed[c["ref"]]
    if c["reference"]:
        continue
    fields = {k: v for k, v in {"main.o": "objectEqual", "executable": "executableEqual",
                                "payload.tar": "payloadEqual"}.items() if k in c["products"]}
    project = c.get("appDefinition", {}).get("kind") == "xcode-project"
    pairs = []
    for i, a in enumerate((row["first"], row["second"]), 1):
        for j, b in enumerate((ref["first"], ref["second"]), 1):
            pairs.append({"candidateReplica": i, "appleReplica": j,
                          "inputsComparable": (
                              all(a["provenance"][k] == b["provenance"][k] for k in ("source", "dependencies.sha256"))
                              if project else a["manifest"]["source.sha256"] == b["manifest"]["source.sha256"]
                              and c["profile"] == ref["case"]["profile"]
                              and c["appDefinition"] == ref["case"]["appDefinition"]
                          ) if a and b else None,
                          "matches": product_matches(a, b, fields)})
    row["referenceMatches"] = pairs
    row["referenceComparable"] = all_matches(p["inputsComparable"] for p in pairs)
    for key, field in fields.items():
        row[field] = all_matches(p["matches"][key] for p in pairs)
def classic_regression(case, data):
    root, m = data["root"], data["manifest"]
    require({"source.json", "upstream-source.json", "upstream-source.nar", "tools.sha256"} <= m.keys(),
            "incomplete classic linker evidence")
    require(read_json(root / "source.json") == case["source"], "wrong upstream source selection")
    require((root / "upstream-source.nar").read_text().strip() == read_json(root / "upstream-source.json")["hash"],
            "wrong upstream source identity")
    tests = {}
    for name in case["tests"]:
        require({name + ".log", name + ".exit"} <= m.keys(), "missing upstream Makefile result")
        status = int((root / (name + ".exit")).read_text())
        lines = (root / (name + ".log")).read_text().splitlines()
        tests[name] = "PASS" if status == 0 and "PASS " + name in lines and not any(
            line == "FAIL" or line.startswith(("FAIL ", "FAIL\t")) for line in lines) else "FAIL"
    rc = int(any(code != "PASS" for code in tests.values()))
    require(rc == data["exit"], "classic Makefile exit mismatch")
    return {"status": "complete", "tests": tests, "exit": rc, "tools": m["tools.sha256"],
            "source": m["upstream-source.nar"]}


def regression(case, replica):
    data, outcome = safe_read(case, replica)
    if not data:
        return outcome
    root, m = data["root"], data["manifest"]
    build = {}
    try:
        if case["suite"] == "classic-ld64":
            return classic_regression(case, data)
        if not {"source.json", "linker.sha256", "upstream-source.json", "upstream-source.nar", "switches.json", "linker.json"} <= m.keys():
            return {"status": "build-failed", "exit": data["exit"]} if data["exit"] else {"status": "invalid", "detail": "missing suite inputs"}
        require(read_json(root / "linker.json") == case["linkerDefinition"], "wrong linker definition")
        require(read_json(root / "switches.json") == case["runtime"], "wrong linker runtime switches")
        suite = read_json(root / "source.json")
        require(suite == case["source"], "wrong suite")
        source = read_json(root / "upstream-source.json")
        nar = (root / "upstream-source.nar").read_text().strip()
        require(source["uri"] == case["source"]["uri"] and nar == source["hash"] and nar.startswith("sha256-"), "invalid upstream source identity")
        compiler_suite = case["suite"] == "compiler-suite"
        if not compiler_suite:
            require({"cmake-site.log", "lit.site.cfg.py"} <= m.keys(), "missing generated upstream site")
        prefix = "test-suite :: " if compiler_suite else "lld :: MachO/"
        if compiler_suite:
            sdk_identity = "apple-sdk.txt" if case.get("reference") else "sdk.nar"
            require({"artifacts.json", sdk_identity, "tools.sha256", "lit-source.json", "toolchain.cmake", "build.exit"} <= m.keys(), "incomplete compiler-suite evidence")
            lit_source = read_json(root / "lit-source.json")
            require(lit_source["uri"] == case["lit"] and lit_source["hash"].startswith("sha256-"), "invalid lit source identity")
            artifacts = read_json(root / "artifacts.json")
            require(isinstance(artifacts, list) and artifacts, "empty CMake artifact inventory")
            paths = [a["path"] for a in artifacts]
            names = [a["name"] for a in artifacts]
            require(len(set(names)) == len(names) and len(set(paths)) == len(paths), "duplicate CMake artifact")
            require(all(any(p.startswith(d + "/") for d in case["directories"]) and not Path(p).is_absolute()
                        and ".." not in Path(p).parts and Path(p).as_posix() == p for p in paths), "unsafe artifact path")
            expected_files = {"executables/" + p for p in paths}
            retained = {p for p in m if p.startswith("executables/")}
            require(retained <= expected_files, "wrong retained executable inventory")
            build_rc = int((root / "build.exit").read_text())
            require(0 <= build_rc <= 255, "invalid CMake build exit")
            # Missing successful outputs remain invalid, but other products survive.
            completed = set()
            if "ninja.log" in m:
                for line in (root / "ninja.log").read_text().splitlines()[1:]:
                    fields = line.split("\t")
                    if len(fields) == 5:
                        completed.add(fields[3])
            require(retained <= {"executables/" + p for p in completed}, "uncompleted Ninja output")
            build = {"executables": dict.fromkeys(paths), "productErrors": {},
                     "buildExit": build_rc,
                     "artifactInventory": m["artifacts.json"], "sdk": m[sdk_identity], "tools": m["tools.sha256"],
                     "litSource": read_json(root / "lit-source.json")["hash"], "toolchain": m["toolchain.cmake"]}
            if build_rc == 0:
                for path in sorted(expected_files - retained):
                    build["productErrors"][path] = "missing successful executable"
            for path in sorted(retained):
                try:
                    inspect_unsigned(root / path, case["triple"])
                    build["executables"][path.removeprefix("executables/")] = m[path]
                except (OSError, ValueError, subprocess.SubprocessError) as exc:
                    build["productErrors"][path] = str(exc)
        # Reporting is a separate observation. Missing or malformed lit output
        # must not erase independently verified CMake/Ninja products.
        require({"lit.exit", "lit.json", "discovered.txt"} <= m.keys(), "missing native lit report")
        inventory = (root / "discovered.txt").read_text().splitlines()
        require(inventory and inventory[0] == "-- Available Tests --", "invalid native lit inventory")
        names = [line.strip() for line in inventory[1:] if line.strip()]
        require(names and all(name.startswith(prefix) for name in names), "unexpected discovered suite")
        discovered = {name.removeprefix(prefix) for name in names}
        require(len(discovered) == len(names), "duplicate discovered test")
        if compiler_suite:
            require(discovered == {p + ".test" for p in paths}, "CMake artifacts and lit inventory disagree")
        elif not case["discover"]:
            require(discovered == set(case["tests"]), "wrong explicit lit inventory")
        tests = {}
        native_tests = read_json(root / "lit.json")["tests"]
        require(native_tests, "empty native lit report")
        for t in native_tests:
            require(t["name"].startswith(prefix), "unexpected upstream suite name")
            name = t["name"].removeprefix(prefix)
            require(name not in tests, "duplicate test")
            allowed = {"PASS", "FLAKYPASS", "XFAIL", "XPASS", "FAIL", "UNSUPPORTED", "UNRESOLVED", "TIMEOUT"}
            if compiler_suite:
                allowed |= {"NOEXE", "NOCHANGE"}
            require(t["code"] in allowed, "unknown lit result")
            tests[name] = t["code"]
        require(set(tests) == discovered, "incomplete discovered lit suite")
        rc = int((root / "lit.exit").read_text())
        require(rc == int(any(code in {"FAIL", "XPASS", "UNRESOLVED", "TIMEOUT", "NOEXE"} for code in tests.values())), "native lit result/exit disagreement")
        require(data["exit"] == (build.get("buildExit", 0) or rc), "worker exit disagreement")
        return {"status": "invalid" if build.get("productErrors") else "complete", "tests": tests, "exit": rc, "linker": m["linker.sha256"],
                "source": m["upstream-source.nar"], "switches": m["switches.json"], "definition": m["linker.json"], **build}
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.SubprocessError) as exc:
        return {"status": "invalid", "detail": str(exc), "exit": data["exit"], **build}

regressions = []
for case in plan["regressionCases"]:
    outcomes = [regression(case, r) for r in (1, 2)]
    reproduced = all(r["status"] == "complete" for r in outcomes) and outcomes[0] == outcomes[1]
    regressions.append({"case": case, "replicas": outcomes,
                        "outcomeMatches": outcome_matches(*outcomes),
                        "reproduced": reproduced})

def suite_products(row, replica):
    outcome = row["replicas"][replica - 1]
    if "executables" not in outcome:
        return None
    data, _ = safe_read(row["case"], replica)
    return {"root": data["root"], "manifest": {
        "executables/" + p: h for p, h in outcome["executables"].items() if h is not None
    }}

suite_rows = {r["case"]["id"]: r for r in regressions if r["case"]["suite"] == "compiler-suite"}
for row in suite_rows.values():
    paths = sorted({"executables/" + p for o in row["replicas"] for p in o.get("executables", {})})
    row["independentMatches"] = product_matches(suite_products(row, 1), suite_products(row, 2), paths)
    row["reproduced"] = row["reproduced"] and all_matches(row["independentMatches"].values()) is True
    if not row["case"]["reference"]:
        ref = suite_rows[row["case"]["ref"]]
        paths = sorted(set(paths) | {"executables/" + p for o in ref["replicas"] for p in o.get("executables", {})})
        row["referenceMatches"] = [
            {"candidateReplica": i, "appleReplica": j,
             "matches": product_matches(suite_products(row, i), suite_products(ref, j), paths)}
            for i in (1, 2) for j in (1, 2)
        ]
for row in regressions:
    # Native lit decides which outcomes fail execution. Explicit required
    # test selections and compiler build-only checks still demand actual PASS,
    # not XFAIL, UNSUPPORTED or flaky results. Directory discovery is research.
    strict = not row["case"]["discover"] or row["case"]["suite"] == "compiler-suite"
    row["testsPassed"] = row["reproduced"] and all(
        r["exit"] == 0 and r.get("buildExit", 0) == 0 and (not strict or all(code == "PASS" for code in r["tests"].values()))
        for r in row["replicas"])
regressions_ok = all(row["testsPassed"] for row in regressions)

measured = {r["case"]["id"]: all(o["status"] in ("complete", "build-failed") for o in r["replicas"]) for r in observed.values()}
# A differing native test outcome is still a measurement, not missing evidence.
measured.update({r["case"]["id"]: all(o["status"] == "complete" for o in r["replicas"]) for r in regressions})
all_measured = bool(planned_ids) and set(measured) == set(planned_ids) and all(measured.values())
references_reproduced = all(r["reproducible"] for r in observed.values() if r["case"]["reference"])
# WPT-style shared comparisons: report exact byte classes for the same
# application and target, including every validated replica and partial product.
# This is byte equality, not a claim that all build inputs are identical.
cohorts = {}
for row in observed.values():
    case = row["case"]
    for product in case["products"]:
        key = (case["app"], case["target"], product)
        for replica, name in enumerate(("first", "second"), 1):
            cohorts.setdefault(key, []).append(
                ({"case": case["id"], "replica": replica}, row[name], product))
for row in suite_rows.values():
    case = row["case"]
    for replica in (1, 2):
        artifact = suite_products(row, replica)
        if artifact is None:
            continue
        for product in artifact["manifest"]:
            key = ("llvm-test-suite", case["target"], product)
            cohorts.setdefault(key, []).append(
                ({"case": case["id"], "replica": replica}, artifact, product))
cross_implementation = [
    {"app": app, "target": target, "product": product, "groups": equality_groups(entries)}
    for (app, target, product), entries in sorted(cohorts.items())
]
summary = {"plan": plan, "identity": identity, "crossImplementation": cross_implementation, "observations": [{k: v for k, v in row.items() if k not in ("first", "second")} for row in observed.values()],
           "upstreamRegressions": regressions,
           "regressionsPassed": regressions_ok, "allSelectedMeasured": all_measured,
           "referencesReproduced": references_reproduced}
(report / "results.json").write_text(json.dumps(summary, indent=2) + "\n")
if not all_measured or not references_reproduced or not regressions_ok:
    raise SystemExit("Fresh evidence, native reference or regression gate failed; inspect the report.")
