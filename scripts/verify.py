"""Current-attempt plan/evidence verification; no historical imports."""
import hashlib
import json
import os
import plistlib
import re
from pathlib import Path
import subprocess
import tarfile

def read_json(path):
    return json.loads(path.read_text())


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def verify_manifest(root):
    require(root.is_dir() and not root.is_symlink(), "nonregular evidence directory")
    require(not any(parent.is_symlink() for parent in root.parents), "symlink evidence parent")
    manifest_file = root / "SHA256SUMS"
    entries = list(root.rglob("*"))
    require(all(not p.is_symlink() and (p.is_file() or p.is_dir()) for p in entries), "nonregular evidence tree")
    require(manifest_file.is_file(), "missing manifest")
    # Recompute the worker's canonical checksum inventory from actual files.
    # Never interpret a path supplied by the uploaded checksum manifest.
    names = sorted((p.relative_to(root).as_posix() for p in entries if p.is_file() and p != manifest_file), key=os.fsencode)
    require(all(not any(c in name for c in "\\\n\r") for name in names), "unsupported evidence filename")
    hashes = {name: digest(root / name) for name in names}
    require(manifest_file.read_bytes() == b"".join(
        h.encode("ascii") + b"  ./" + os.fsencode(n) + b"\n" for n, h in hashes.items()), "manifest or checksum mismatch")
    return hashes


def read_evidence(root, case, replica, identity):
    if not root.exists() and not root.is_symlink():
        return None
    manifest = verify_manifest(root)
    require({"identity.json", "case.json", "worker.exit", "worker.log", "host.txt"} <= manifest.keys(), "missing worker identity")
    require(read_json(root / "identity.json") == identity, "wrong run attempt or plan")
    require(read_json(root / "case.json") == case | {"replica": replica}, "wrong case")
    require(all((root / name).stat().st_size > 0 for name in ("host.txt", "worker.log")), "empty host or command log")
    rc = int((root / "worker.exit").read_text())
    require(0 <= rc <= 255, "invalid worker exit")
    return {"root": root, "manifest": manifest, "exit": rc}


def equal(a, b):
    rc = subprocess.run(["cmp", "-s", str(a), str(b)]).returncode
    require(rc in (0, 1), f"cmp failed: {rc}")
    return rc == 0


def product_matches(a, b, products):
    """Report exact original bytes independently of other products and input identities."""
    return {key: (a["manifest"][key] == b["manifest"][key]
                  and equal(Path(a["root"]) / key, Path(b["root"]) / key))
            if a and b and key in a["manifest"] and key in b["manifest"] else None
            for key in products}


def source_identity(root, manifest, definition, lock):
    key = definition.get("sourceKey")
    if key is None:
        return None
    require("source.nar" in manifest, "missing upstream source NAR")
    actual = (root / "source.nar").read_text().strip()
    node = lock["nodes"][lock["root"]]["inputs"][key]
    require(actual == lock["nodes"][node]["locked"]["narHash"], "wrong locked source NAR")
    return actual

def inspect_unsigned(executable, triple, mode="arch"):
    arch = triple.split("-", 1)[0]
    archs = subprocess.check_output(["llvm-lipo", "-archs", str(executable)],
                                    text=True, timeout=30).split()
    require(archs == [arch], "wrong Mach-O architecture inventory")
    headers = subprocess.check_output(
        ["llvm-objdump", "--macho", "--arch=all", "--private-headers", str(executable)], timeout=30)
    prefixes = ["OBJECT" if mode == "object" else "EXEC"]
    if mode != "object":
        prefixes.append("SIM" if triple.endswith("-simulator") else "DEV")
    subprocess.run(["FileCheck", "tests/evidence/unsigned-macho.check", "--ignore-case",
                    "--implicit-check-not=LC_CODE_SIGNATURE", "--check-prefixes=" + ",".join(prefixes)],
                   input=headers, check=True, timeout=30)

# Recognize the standard Mach-O/fat magic bytes only; LLVM parses all slices.
# Never extract an untrusted archive path onto disk.
def inspect_bundle_members(tar, main):
    magic = {bytes.fromhex(x) for x in (
        "feedface", "cefaedfe", "feedfacf", "cffaedfe",
        "cafebabe", "bebafeca", "cafebabf", "bfbafeca")}
    for member in tar.getmembers():
        if not member.isfile() or member.name == main:
            continue
        with tar.extractfile(member) as stream:
            prefix = stream.read(4)
            if prefix not in magic:
                continue
            binary = prefix + stream.read()
        # Java class files share the big-endian fat Mach-O magic.
        if prefix == bytes.fromhex("cafebabe") and subprocess.check_output(
                ["file", "-b", "-"], input=binary, timeout=30).startswith(b"compiled Java class data"):
            continue
        headers = subprocess.check_output(
            ["llvm-objdump", "--macho", "--arch=all", "--private-headers", "-"],
            input=binary, timeout=30)
        require(headers.strip() and b"LC_CODE_SIGNATURE" not in headers,
                f"signed or unreadable embedded Mach-O: {member.name}")


apple_inputs = {"xcode.txt", "sdk-version.txt", "sdk-build.txt"}


# A single original-product validator for small fixtures, projects and CMake suites.
LINK_INPUTS = {"linker.sha256"}


def validate_products(case, data, products):
    root, m = data["root"], data["manifest"]
    valid, errors = {}, {}
    for product in products:
        try:
            require(product in m, "missing completed product")
            if product == "payload.tar":
                require("executable" in valid, "payload has no validated executable")
                validate_payload(case, root)
            else:
                require(product in ("main.o", "executable") or product.startswith("executables/"),
                        "unknown declared application product")
                if product == "executable" and case["appDefinition"]["kind"] != "xcode-project":
                    require(LINK_INPUTS <= m.keys(), "missing link inputs")
                inspect_unsigned(root / product, case["triple"], "object" if product == "main.o" else "arch")
            valid[product] = m[product]
        except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, plistlib.InvalidFileException,
                AttributeError, IndexError, subprocess.SubprocessError) as exc:
            errors[product] = str(exc)
    return valid, errors


def application(case, data):
    m = data["manifest"]
    stage = data["stage"]
    failure = None
    if data["exit"]:
        failure = {"status": "build-failed" if stage in {"compile", "link", "build", "package"} else "unavailable",
                   "stage": stage, "exit": data["exit"]}
    project = case["appDefinition"]["kind"] == "xcode-project"
    products = case["products"]
    if failure:
        products = [p for p in products if p in m]
    if failure and not products and failure["status"] != "build-failed":
        return failure
    # Even a rejected compile or project build must establish its inputs.
    inputs = {"tools.sha256"} if project else {"compiler.sha256"}
    if case["sdk"] == "apple":
        inputs |= apple_inputs
    else:
        inputs.add("sdk.nar")
        if project:
            inputs.add("isim.nar")
            if case["appDefinition"].get("swift"):
                inputs.add("swift.nar")
    require(inputs <= m.keys(), "missing application inputs")
    valid, errors = validate_products(case, data, products)
    if not project and stage == "link" and not LINK_INPUTS <= m.keys():
        errors["link-inputs"] = "missing failed link inputs"
    outcome = failure or {"status": "complete", "exit": 0}
    if errors:
        outcome = outcome | {"status": "invalid", "productErrors": errors}
    outcome["sha256"] = valid
    return outcome


def validate_payload(case, root):
    app = case["appDefinition"]
    leaf = app["leaf"]
    project = app["kind"] == "xcode-project"
    with tarfile.open(root / "payload.tar") as tar:
        names = tar.getnames()
        require(names and len(set(names)) == len(names), "duplicate or empty payload")
        require(all(n and Path(n).parts and not Path(n).is_absolute() and ".." not in Path(n).parts
                    and Path(n).as_posix() == n for n in names), "unsafe payload path")
        name = leaf + ".app" if project else app["bundleName"]
        executable = name + "/" + leaf
        expected = {name, executable}
        require(all(Path(n).parts[0] == name for n in names), "wrong application root")
        require(tar.getmember(name).isdir(), "invalid bundle root")
        plist = tar.getmember(name + "/Info.plist")
        require(plist.isfile(), "nonregular Info.plist")
        require(plistlib.loads(tar.extractfile(plist).read())["CFBundleExecutable"] == leaf,
                "wrong declared executable name")
        if project:
            require(not any("_CodeSignature" in Path(n).parts or Path(n).name == "embedded.mobileprovision"
                            for n in names), "signed application payload")
            inspect_bundle_members(tar, executable)
        else:
            for relative in sorted({"Info.plist"} | {r["destination"] for r in app.get("resources", [])}):
                member = name + "/" + relative
                require(tar.getmember(member).isfile(), "invalid bundle input")
                expected.add(member)
                for parent in Path(member).parents:
                    if str(parent) != ".":
                        require(tar.getmember(str(parent)).isdir(), "invalid bundle directory")
                        expected.add(str(parent))
        if not project:
            require(set(names) == expected, "wrong payload members")
        member = tar.getmember(executable)
        require(member.isfile() and tar.extractfile(member).read() == (root / "executable").read_bytes(),
                "payload/executable mismatch")


def classic_regression(case, data):
    root, m = data["root"], data["manifest"]
    require("tools.sha256" in m, "incomplete classic linker evidence")
    require("make-recursive.txt" in m, "missing upstream Makefile report")
    report = (root / "make-recursive.txt").read_text()
    results = re.findall(r"^cwd:[ \t]+\$root/([^\n]+)\ncmd:[^\n]*\nexit:[ \t]+([0-9]+)$", report, re.MULTILINE)
    require(sorted(name for name, _ in results) == sorted(case["tests"]), "incomplete upstream Makefile inventory")
    require(all(0 <= int(status) <= 65535 for _, status in results), "invalid native wait status")
    require(data["exit"] == 0, "classic Makefile collection incomplete")
    return {"status": "complete", "exit": data["exit"]}


def regression(case, data):
    root, m = data["root"], data["manifest"]
    if case["suite"] == "classic-ld64":
        return classic_regression(case, data)
    stage = data["stage"]
    compiler_suite = case["suite"] == "compiler-suite"
    llvm_suite = case["suite"] == "upstream-llvm"
    if data["exit"] and stage == "configure" and not compiler_suite:
        return {"status": "unavailable", "stage": stage, "exit": data["exit"]}
    if compiler_suite:
        required = {"tools.sha256", "toolchain.cmake"}
        required |= apple_inputs if case.get("reference") else {"sdk.nar"}
    else:
        required = {"lit.site.cfg.py"} | (
            {"llvm-config.txt", "llvm-tools.json", "CMakeCache.txt"} if llvm_suite else {"linker.sha256", "linker-version.txt"})
    if not required <= m.keys():
        status = "unavailable" if data["exit"] and stage != "configure" else "invalid"
        return {"status": status, "exit": data["exit"], "detail": "missing suite inputs"}
    if compiler_suite:
        if data["exit"] and stage == "configure":
            return {"status": "build-failed", "stage": stage, "exit": data["exit"]}
        require("ninja-targets.txt" in m, "missing native Ninja target inventory")
        primary = {}
        for path, rule in re.findall(r"^(.+): ([A-Za-z0-9_]+_EXECUTABLE_LINKER__\S+)$",
                                     (root / "ninja-targets.txt").read_text(), re.MULTILINE):
            primary.setdefault(rule, path)
        paths = [p for p in primary.values() if any(p.startswith(d + "/") for d in case["directories"])]
        require(paths and len(paths) == len(set(paths)) and all(
            re.fullmatch(r"([A-Za-z0-9_+.-]+/)*[A-Za-z0-9_+.-]+", p)
            and not {".", ".."} & set(p.split("/")) for p in paths), "invalid Ninja executable inventory")
        expected_files = {"executables/" + p for p in paths}
        retained = {p for p in m if p.startswith("executables/")}
        require(retained <= expected_files, "wrong retained executable inventory")
        require(not data["exit"] or stage == "build", "incomplete CMake product collection")
        build_rc = data["exit"]
        # Missing successful outputs remain invalid, but other products survive.
        completed = set()
        if "ninja.log" in m:
            for line in (root / "ninja.log").read_text().splitlines()[1:]:
                fields = line.split("\t")
                if len(fields) == 5:
                    completed.add(fields[3])
        require(retained <= {"executables/" + p for p in completed}, "uncompleted Ninja output")
        # A successful Ninja edge must retain its product, even after other targets fail.
        successful_files = expected_files if build_rc == 0 else (
            expected_files & {"executables/" + p for p in completed})
        valid, errors = validate_products(case, data, sorted(successful_files))
        return {"status": "invalid" if errors else "complete", "exit": build_rc,
                "sha256": dict.fromkeys(sorted(expected_files)) | valid, "productErrors": errors}
    if llvm_suite:
        config = (root / "llvm-config.txt").read_text().splitlines()
        require(len(config) == 7 and config[0] == case["source"]["release"].removeprefix("llvmorg-"),
                "wrong packaged LLVM version")
        if case["project"] == "clang":
            require({"clang-version.txt", "clang-resource-dir.txt"} <= m.keys(),
                    "missing packaged Clang identity")
            require("clang version " + case["source"]["release"].removeprefix("llvmorg-")
                    in (root / "clang-version.txt").read_text(), "wrong Clang version")
    if not llvm_suite and case["mode"] == "matching":
        require("LLD " + case["source"]["release"].removeprefix("llvmorg-")
                in (root / "linker-version.txt").read_text(), "wrong packaged LLD version")
    prefix = ({"llvm": "LLVM", "clang": "Clang"}[case["project"]] + " :: " + case["directory"] + "/"
              if llvm_suite else "lld :: MachO/")
    # Only actual upstream regression suites need native lit results.
    require("lit.json" in m, "missing native lit report")
    require(not data["exit"] or stage == "test", "incomplete lit execution")
    if case["discover"]:
        require("discovered.txt" in m, "missing native discovery")
        inventory = (root / "discovered.txt").read_text().splitlines()
        require(inventory and inventory[0] == "-- Available Tests --", "invalid native lit inventory")
        expected = [line.strip() for line in inventory[1:] if line.strip()]
        require(all(name.startswith(prefix) for name in expected), "unexpected discovered suite")
    else:
        expected = [prefix + name for name in case["tests"]]
    native_tests = read_json(root / "lit.json")["tests"]
    names = [t["name"] for t in native_tests]
    require(names and len(names) == len(set(names)), "empty or duplicate native tests")
    require(sorted(names) == sorted(expected), "incomplete or unexpected lit suite")
    require(all(isinstance(t["code"], str) and t["code"] for t in native_tests), "missing native result code")
    return {"status": "complete", "exit": data["exit"]}

def main():
    subprocess.run(["git", "diff", "--quiet", "HEAD", "--"], check=True)
    require(subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
            == os.environ["GITHUB_SHA"], "wrong checkout")
    lock = read_json(Path("flake.lock"))
    plan = read_json(Path("plan.json"))
    identity = read_json(Path("run.json"))
    require(identity == {"commit": os.environ["GITHUB_SHA"], "run": os.environ["GITHUB_RUN_ID"],
                         "attempt": os.environ["GITHUB_RUN_ATTEMPT"], "plan": digest(Path("plan.json"))},
            "resolved plan belongs to another run attempt")
    cases = plan["cases"] + plan["regressionCases"]
    planned_ids = [c["id"] for c in cases]
    assigned_ids = [case for s in plan["shards"] for case in s["caseIds"]]
    require(len(set(planned_ids)) == len(planned_ids) and sorted(assigned_ids) == sorted(planned_ids),
            "duplicate or missing planned cases")
    shards = {case: s["id"] for s in plan["shards"] for case in s["caseIds"]}

    def evidence_root(case, replica):
        return Path("results") / f'shard-{identity["attempt"]}-{shards[case["id"]]}-{replica}' / f'result-{case["id"]}-{replica}'

    def measure(case, replica):
        rc = None
        try:
            data = read_evidence(evidence_root(case, replica), case, replica, identity)
            if data is None:
                return {"status": "missing"}
            root, manifest, rc = data["root"], data["manifest"], data["exit"]
            require(("failure-stage.txt" in manifest) == bool(rc), "inconsistent failure stage")
            data["stage"] = (root / "failure-stage.txt").read_text().strip() if rc else None
            require(not rc or data["stage"], "empty failure stage")
            if rc and data["stage"] == "setup":
                outcome = {"status": "unavailable", "stage": "setup", "exit": rc}
            else:
                source_identity(root, manifest, case.get("appDefinition", case.get("source")), lock)
                outcome = (regression if "suite" in case else application)(case, data)
        except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError, subprocess.SubprocessError) as exc:
            outcome = {"status": "invalid", "detail": str(exc)}
            if rc is not None:
                outcome["exit"] = rc
        return outcome


    observations = {case["id"]: {"replicas": [measure(case, r) for r in (1, 2)]} for case in cases}
    definitions = {case["id"]: case for case in cases}


    def products(case, replica):
        return {"root": evidence_root(case, replica), "manifest": {
            p: h for p, h in observations[case["id"]]["replicas"][replica - 1].get("sha256", {}).items() if h is not None
        }}


    def product_names(case):
        return set(case.get("products", [])) | {
            p for o in observations[case["id"]]["replicas"] for p in o.get("sha256", {})
        }


    # One comparison route for individual applications and CMake-discovered products.
    for case in cases:
        row = observations[case["id"]]
        if "ref" not in case:
            continue
        names = product_names(case)
        row["independentMatches"] = product_matches(products(case, 1), products(case, 2), sorted(names))
        if not case["reference"]:
            ref = definitions[case["ref"]]
            names = sorted(names | product_names(ref))
            row["referenceMatches"] = [
                {"candidateReplica": i, "appleReplica": j,
                 "matches": product_matches(products(case, i), products(ref, j), names)}
                for i in (1, 2) for j in (1, 2)
            ]

    all_measured = bool(cases) and all(
        o["status"] in ("complete", "build-failed") for row in observations.values() for o in row["replicas"])
    report = Path("report")
    report.mkdir(exist_ok=True)
    summary = {"identity": identity, "observations": observations, "allSelectedMeasured": all_measured}
    (report / "results.json").write_text(json.dumps(summary, indent=2) + "\n")
    if not all_measured:
        raise SystemExit("Missing, unavailable or invalid fresh evidence; inspect the report.")


if __name__ == "__main__":
    main()
