"""Current-attempt plan/evidence verification; no historical imports."""
import hashlib
import json
import os
import plistlib
import re
from pathlib import Path
import subprocess
import tarfile

from ninja_evidence import completed_paths, executable_paths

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
    require({"measurement.json", "worker.log", "host.txt"} <= manifest.keys(), "missing worker identity")
    record = read_json(root / "measurement.json")
    require({k: record[k] for k in ("identity", "case", "replica")} ==
            {"identity": identity, "case": case["id"], "replica": replica}, "wrong measurement identity")
    require(all((root / name).stat().st_size > 0 for name in ("host.txt", "worker.log")), "empty host or command log")
    rc, stage = record["exit"], record["stage"]
    require(type(rc) is int and 0 <= rc <= 255, "invalid worker exit")
    require((rc == 0 and stage is None) or (rc != 0 and isinstance(stage, str) and stage.strip()),
            "inconsistent failure stage")
    return {"root": root, "manifest": manifest, "exit": rc, "stage": stage}


def equal(a, b):
    rc = subprocess.run(["cmp", "-s", str(a), str(b)]).returncode
    require(rc in (0, 1), f"cmp failed: {rc}")
    return rc == 0


def product_matches(a, b, products):
    """Compare validated original paths; absent products remain unknown."""
    return {p: equal(a[p], b[p]) if p in a and p in b else None for p in products}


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
                   input=headers, check=True, timeout=30,
                   env={k: v for k, v in os.environ.items() if k != "FILECHECK_OPTS"})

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


def sdk_inputs(case):
    if case["host"] == "macos":
        return {"xcode.txt", "sdk-version.txt", "sdk-build.txt"}
    app = case.get("appDefinition", {})
    return {"sdk.nar"} | {name + ".nar" for name in ("builder", "swift") if name + "Package" in app}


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
                if product == "executable" and "main.o" in case.get("products", []):
                    require(LINK_INPUTS <= m.keys(), "missing link inputs")
                inspect_unsigned(root / product, case["triple"], "object" if product == "main.o" else "arch")
            valid[product] = m[product]
        except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, plistlib.InvalidFileException,
                AttributeError, IndexError, subprocess.SubprocessError) as exc:
            errors[product] = str(exc)
    return valid, errors


def build_outcome(data):
    # Only native application build commands establish a measured rejection.
    # Site preparation, collection and evidence packaging are infrastructure.
    rc, stage = data["exit"], data["stage"]
    return {"status": ("build-failed" if stage in {"configure", "compile", "link", "build"}
                       else "unavailable") if rc else "complete",
            "stage": stage, "exit": rc}


def application_inputs(case):
    return {"tools.sha256"} | sdk_inputs(case)


def application(case, data):
    m = data["manifest"]
    outcome = build_outcome(data)
    products = case["products"]
    staged = "main.o" in products
    if data["exit"]:
        products = [p for p in products if p in m]
    if outcome["status"] == "unavailable" and not products:
        return outcome
    # Even a rejected build must establish its inputs.
    require(application_inputs(case) <= m.keys(), "missing application inputs")
    valid, errors = validate_products(case, data, products)
    if staged and data["stage"] == "link" and not LINK_INPUTS <= m.keys():
        errors["link-inputs"] = "missing failed link inputs"
    if errors:
        outcome = outcome | {"status": "invalid", "productErrors": errors}
    outcome["sha256"] = valid
    return outcome


def validate_payload(case, root):
    app = case["appDefinition"]
    leaf = app["leaf"]
    with tarfile.open(root / "payload.tar") as tar:
        names = tar.getnames()
        require(names and len(set(names)) == len(names), "duplicate or empty payload")
        require(all(n and Path(n).parts and not Path(n).is_absolute() and ".." not in Path(n).parts
                    and Path(n).as_posix() == n for n in names), "unsafe payload path")
        name = leaf + ".app"
        executable = name + "/" + leaf
        require(all(Path(n).parts[0] == name for n in names), "wrong application root")
        require(tar.getmember(name).isdir(), "invalid bundle root")
        plist = tar.getmember(name + "/Info.plist")
        require(plist.isfile(), "nonregular Info.plist")
        require(plistlib.loads(tar.extractfile(plist).read())["CFBundleExecutable"] == leaf,
                "wrong declared executable name")
        require(not any("_CodeSignature" in Path(n).parts or Path(n).name == "embedded.mobileprovision"
                        for n in names), "signed application payload")
        inspect_bundle_members(tar, executable)
        if "main.o" in case["products"]:
            expected = {name, executable}
            for relative in sorted({"Info.plist"} | {r["destination"] for r in app.get("resources", [])}):
                member = name + "/" + relative
                require(tar.getmember(member).isfile(), "invalid bundle input")
                expected.add(member)
                for parent in Path(member).parents:
                    if str(parent) != ".":
                        require(tar.getmember(str(parent)).isdir(), "invalid bundle directory")
                        expected.add(str(parent))
            require(set(names) == expected, "wrong payload members")
        member = tar.getmember(executable)
        require(member.isfile() and tar.extractfile(member).read() == (root / "executable").read_bytes(),
                "payload/executable mismatch")


def classic_regression(case, data):
    root = data["root"]
    report = (root / "make-recursive.txt").read_text()
    results = re.findall(r"^cwd:[ \t]+\$root/([^\n]+)\ncmd:[^\n]*\nexit:[ \t]+([0-9]+)$", report, re.MULTILINE)
    require(sorted(name for name, _ in results) == sorted(case["tests"]), "incomplete upstream Makefile inventory")
    require(all(0 <= int(status) <= 65535 for _, status in results), "invalid native wait status")
    require(data["exit"] == 0, "classic Makefile collection incomplete")
    return {"status": "complete", "exit": data["exit"]}


def regression(case, data):
    root, m = data["root"], data["manifest"]
    stage = data["stage"]
    suite = case["suite"]
    compiler_suite = suite == "compiler-suite"
    require(suite in ("classic-ld64", "compiler-suite", "lit"), "unknown regression suite")
    if not compiler_suite and data["exit"] and stage != "test":
        return build_outcome(data)
    if suite == "classic-ld64":
        required = {"tools.sha256", "make-recursive.txt"}
    elif compiler_suite:
        outcome = build_outcome(data)
        if outcome["status"] == "unavailable" and not any(p.startswith("executables/") for p in m):
            return outcome
        required = application_inputs(case) | {"toolchain.cmake"}
        require(required <= m.keys(), "missing application inputs")
    else:
        required = {"lit.site.cfg.py", "CMakeCache.txt", "llvm-config.txt", "llvm-tools.json"}
        if case["project"] == "lld":
            required.add("linker-version.txt")
    if not required <= m.keys():
        status = "unavailable" if data["exit"] and stage != "configure" else "invalid"
        return {"status": status, "exit": data["exit"], "detail": "missing suite inputs"}
    if suite == "classic-ld64":
        return classic_regression(case, data)
    if compiler_suite:
        if stage == "configure":
            return outcome
        require(any(p.startswith("cmake-reply/index-") for p in m), "missing native CMake target inventory")
        paths = executable_paths(root / "cmake-reply", case["directories"])
        expected_files = {"executables/" + p for p in paths}
        retained = {p for p in m if p.startswith("executables/")}
        require(retained <= expected_files, "wrong retained executable inventory")
        require(not data["exit"] or stage == "build", "incomplete CMake product collection")
        build_rc = data["exit"]
        # Missing successful outputs remain invalid, but other products survive.
        completed = {"executables/" + p for p in completed_paths(root / "ninja.log")}
        require(retained <= completed, "uncompleted Ninja output")
        # A successful Ninja edge must retain its product, even after other targets fail.
        successful_files = expected_files if build_rc == 0 else (
            expected_files & completed)
        valid, errors = validate_products(case, data, sorted(successful_files))
        return outcome | {"status": "invalid" if errors else outcome["status"],
                          "sha256": dict.fromkeys(sorted(expected_files)) | valid, "productErrors": errors}
    # Native Nix path-info records the NAR identity of every selected package,
    # including Clang or LLD; no separate linker-only checksum is necessary.
    packages = read_json(root / "llvm-tools.json")
    require(isinstance(packages, dict) and len(packages) >= 2
            and all(Path(path).is_absolute() and isinstance(info, dict)
                    and re.fullmatch(r"sha256-[A-Za-z0-9+/]{43}=", info.get("narHash", ""))
                    and type(info.get("narSize")) is int and info["narSize"] > 0
                    for path, info in packages.items()), "invalid native LLVM package inventory")
    config = (root / "llvm-config.txt").read_text().splitlines()
    release = case["source"]["release"].removeprefix("llvmorg-")
    require(len(config) == 7 and config[0] == release, "wrong packaged LLVM version")
    if case["project"] == "clang":
        require({"clang-version.txt", "clang-resource-dir.txt"} <= m.keys(),
                "missing packaged Clang identity")
        require(re.search(r"\bclang version " + re.escape(release) + r"(?![0-9.])",
                          (root / "clang-version.txt").read_text()), "wrong Clang version")
    if case["project"] == "lld":
        release = case["linkerDefinition"]["release"]
        require(re.search(r"\bLLD " + re.escape(release) + r"(?![0-9.])",
                          (root / "linker-version.txt").read_text()),
                "wrong packaged LLD version")
    prefix = {"llvm": "LLVM", "clang": "Clang", "lld": "lld"}[case["project"]] + " :: " + case["directory"] + "/"
    # Only actual upstream regression suites need native lit results.
    require("lit.json" in m, "missing native lit report")
    require(not data["exit"] or stage == "test", "incomplete lit execution")
    if case["tests"] is None:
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
    # Native lit Test.py ResultCode.isFailure and main.py exit semantics.
    # FIXED is a newer native success code; retain it without remapping.
    failures = {"UNRESOLVED", "TIMEOUT", "FAIL", "XPASS"}
    successes = {"EXCLUDED", "SKIPPED", "UNSUPPORTED", "PASS", "FLAKYPASS", "XFAIL", "FIXED"}
    codes = {t["code"] for t in native_tests}
    require(codes <= failures | successes, "unknown native lit result code")
    if data["exit"] == 2:
        return {"status": "unavailable", "stage": stage, "exit": 2}
    require(data["exit"] == int(bool(codes & failures)), "lit exit disagrees with native results")
    # lit counts skipped/excluded tests as non-failures, but they do not
    # establish that the entire selected experiment was measured.
    if codes & {"EXCLUDED", "SKIPPED"}:
        return {"status": "unavailable", "stage": stage, "exit": data["exit"],
                "detail": "native lit skipped or excluded selected tests"}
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
    cases = plan["cases"]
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
            if rc and data["stage"] == "setup":
                outcome = {"status": "unavailable", "stage": "setup", "exit": rc}
            else:
                source_identity(root, manifest, case["source"], lock)
                outcome = (regression if "suite" in case else application)(case, data)
        except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError, subprocess.SubprocessError) as exc:
            outcome = {"status": "invalid", "detail": str(exc)}
            if rc is not None:
                outcome["exit"] = rc
        return outcome


    observations = {case["id"]: {"replicas": [measure(case, r) for r in (1, 2)]} for case in cases}
    definitions = {case["id"]: case for case in cases}


    def products(case, replica):
        return {p: evidence_root(case, replica) / p
                for p, h in observations[case["id"]]["replicas"][replica - 1].get("sha256", {}).items()
                if h is not None}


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
        if case["host"] == "linux":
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
