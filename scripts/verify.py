"""Current-attempt plan/evidence verification; no historical imports."""
from collections import Counter
from functools import cache, partial
import hashlib
import json
import os
import plistlib
import re
from pathlib import Path
import subprocess
import tarfile

from ninja_evidence import completed_paths, executable_paths

MACHO_OBJDUMP = ("llvm-objdump", "--macho", "--arch=all")
MACHO_HEADERS = (*MACHO_OBJDUMP, "--private-headers")

def read_json(path):
    return json.loads(Path(path).read_text())


def write_json(path, value):
    Path(path).write_text(json.dumps(value, indent=2) + "\n")


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def manifest_names(root):
    require(root.is_dir() and not root.is_symlink(), "nonregular evidence directory")
    require(not any(parent.is_symlink() for parent in root.parents), "symlink evidence parent")
    entries = list(root.rglob("*"))
    require(all(not p.is_symlink() and (p.is_file() or p.is_dir()) for p in entries), "nonregular evidence tree")
    names = sorted((p.relative_to(root).as_posix() for p in entries
                    if p.is_file() and p != root / "SHA256SUMS"), key=os.fsencode)
    require(names and all(not any(c in name for c in "\\\n\r") for name in names), "invalid evidence filenames")
    return names


def manifest_contents(root):
    # Derive paths and hashes from the actual tree, not uploaded records.
    hashes = {name: digest(root / name) for name in manifest_names(root)}
    contents = b"".join(h.encode("ascii") + b"  ./" + os.fsencode(n) + b"\n"
                        for n, h in hashes.items())
    return hashes, contents


def write_manifest(root):
    _, contents = manifest_contents(root)
    (root / "SHA256SUMS").write_bytes(contents)


def verify_manifest(root):
    hashes, contents = manifest_contents(root)
    manifest_file = root / "SHA256SUMS"
    require(manifest_file.is_file(), "missing manifest")
    require(manifest_file.read_bytes() == contents, "manifest or checksum mismatch")
    return hashes


def read_evidence(root, case, replica, identity, *, relink=False):
    if not root.exists() and not root.is_symlink():
        return None
    manifest = verify_manifest(root)
    require({"measurement.json", "worker.log", "host.txt"} <= manifest.keys(), "missing worker identity")
    record = read_json(root / "measurement.json")
    require(type(record["replica"]) is int and
            {k: record[k] for k in ("identity", "case", "replica")} ==
            {"identity": identity, "case": case["id"], "replica": replica}, "wrong measurement identity")
    require(all((root / name).stat().st_size > 0 for name in ("host.txt", "worker.log")), "empty host or command log")
    kernel = (root / "host.txt").read_text().splitlines()[0].split()
    require(len(kernel) >= 3 and kernel[0] == {"linux": "Linux", "macos": "Darwin"}[case["host"]],
            "wrong measured host")
    rc, stage = record["exit"], record["stage"]
    require(type(rc) is int and 0 <= rc <= 255, "invalid worker exit")
    require((rc == 0 and stage is None) or (rc != 0 and isinstance(stage, str) and stage.strip()),
            "inconsistent failure stage")
    require(relink or ("relink-input.json" not in manifest and stage != "relink-input"),
            "relink evidence in fresh measurement")
    require(not relink or stage != "compile", "compilation stage in relink measurement")
    return {"root": root, "manifest": manifest, "exit": rc, "stage": stage}


def equal(a, b):
    rc = subprocess.run(["cmp", "-s", str(a), str(b)]).returncode
    require(rc in (0, 1), f"cmp failed: {rc}")
    return rc == 0


def product_matches(a, b, products, differences=None, *, compare=equal):
    """Compare validated products; collect only actual byte mismatches."""
    a_root, a_hashes = a
    b_root, b_hashes = b
    matches = {}
    for p in products:
        ah, bh = a_hashes.get(p), b_hashes.get(p)
        matches[p] = compare(*sorted((a_root / p, b_root / p))) if ah is not None and bh is not None else None
        if matches[p] is False and differences is not None:
            # Equal byte pairs across replicas or configurations need one report.
            kind = "archive" if p == "payload.tar" else "macho"
            pair = tuple(sorted(((ah, a_root / p), (bh, b_root / p))))
            key = (kind, pair[0][0], pair[1][0])
            # Choose the same original artifacts regardless of comparison
            # traversal. Never rewrite or synthesize either byte stream.
            differences[key] = min(pair, differences.get(key, pair))
    return matches


def diagnose_differences(report, differences):
    """Retain native diagnostics without changing original comparison results."""
    # Native text and tar timestamps must not depend on the verifier host.
    # Inherited tar flags could also change the selected inspection action.
    env = {k: v for k, v in os.environ.items() if k != "TAR_OPTIONS"}
    env.update(LC_ALL="C", TZ="UTC")
    for (kind, ah, bh), pair in sorted(differences.items()):
        directory = report / "diagnostics" / f"{kind}-{ah}-{bh}"
        directory.mkdir(parents=True)
        left, right = (path for _, path in pair)
        commands = []

        def capture(name, argv, timeout=60):
            argv = list(map(str, argv))
            record = {"report": name, "argv": argv}
            commands.append(record)
            with (directory / name).open("wb") as stream:
                try:
                    result = subprocess.run(argv, stdin=subprocess.DEVNULL,
                                            stdout=stream, stderr=subprocess.STDOUT, timeout=timeout, env=env)
                    record["exit"] = result.returncode
                except (OSError, subprocess.TimeoutExpired) as exc:
                    record["error"] = str(exc)
            return record.get("exit")

        # Resolve diffoscope lazily, from the same reviewed Nixpkgs lock.
        # Native exit 1 denotes differences; a timeout/error is diagnostic-only.
        capture("diffoscope.txt", ["nix", "shell", "--no-update-lock-file", ".#diffoscope", "-c",
                                  "diffoscope", "--text", "-", "--max-text-report-size", "1048576",
                                  "--timeout", "90", "--", left, right], timeout=300)
        # Native cmp locates the first difference (or EOF) over the entire
        # product, even when the bounded verbose prefix has no differences.
        capture("first-difference.txt", ["cmp", "--", left, right])
        # GNU cmp lists one-based byte offsets and octal byte values.
        # Bound the inspected prefix, not the strict whole-product comparison.
        capture("byte-offsets.txt", ["cmp", "-l", "-n", "65536", "--", left, right])
        # GNU tar lists original member order, mode, owner, size, timestamp
        # and link targets without extracting or normalizing either archive.
        if kind == "archive":
            inspections = (("tar-members", ("tar", "--list", "--verbose", "--numeric-owner",
                           "--full-time", "--quoting-style=escape", "--file")),)
        else:
            inspections = (
                # readobj supplies detailed sections; objdump's private headers
                # already include the Mach-O header and load commands.
                ("llvm-readobj", ("llvm-readobj", "--sections", "--symbols",
                                  "--relocations", "--section-data")),
                ("llvm-objdump", (*MACHO_HEADERS, "--disassemble", "--reloc")),
                ("unwind", (*MACHO_OBJDUMP, "--unwind-info")),
                ("bindings", (*MACHO_OBJDUMP, "--bind", "--lazy-bind",
                              "--weak-bind", "--rebase", "--indirect-symbols")),
                ("dyld-fixups", (*MACHO_OBJDUMP, "--chained-fixups", "--dyld-info", "--exports-trie")),
                ("llvm-nm", ("llvm-nm", "-m", "--numeric-sort")),
                ("dwarf", ("llvm-dwarfdump", "--debug-info", "--debug-line",
                           "--debug-str", "--debug-line-str")),
            )
        for name, argv in inspections:
            a, b = directory / f"{name}-left.txt", directory / f"{name}-right.txt"
            ac = capture(a.name, [*argv, left])
            bc = capture(b.name, [*argv, right])
            if ac == bc == 0:
                capture(f"{name}.diff", ["diff", "-u", "--label", "left", "--label", "right", a, b])
        write_json(directory / "commands.json", {
            "inputs": [{"sha256": sha, "path": str(path)} for sha, path in pair],
            "commands": commands,
        })


def verified_relink_object(root, result, origin, replica, original):
    original_root, hashes = original
    expected = hashes.get("main.o")
    actual = result.get("sha256", {}).get("main.o")
    if actual is not None:
        record = read_json(root / "relink-input.json")
        require(expected is not None and actual == expected
                and type(record["replica"]) is int and record == {
                    "origin": origin, "replica": replica, "sha256": expected}
                and equal(root / "main.o", original_root / "main.o"),
                "relink object does not match independently verified origin")
    else:
        require(result["status"] != "complete", "complete relink has no verified origin object")
        require(not any(sha is not None for sha in result.get("sha256", {}).values()),
                "relink products have no verified origin object")


def installed_sdk(case):
    return case["host"] == "macos" and "assembly" not in case.get("sdkDefinition", {})


def installed_tool(case, role):
    definition = case.get(role + "Definition")
    return (case["host"] == "macos" and definition is not None
            and not ("package" in definition or "sourceKey" in definition))


def needs_xcode(case):
    return installed_sdk(case) or any(installed_tool(case, role) for role in ("compiler", "linker"))


def validate_xcode(root, policy, case):
    versions = (root / "xcode.txt").read_text().splitlines()
    require(f'Xcode {policy["xcodeVersion"]}' in versions and
            f'Build version {policy["xcodeBuild"]}' in versions, "wrong Xcode version")
    if installed_sdk(case):
        sdkname = apple_sdk_name(case["triple"])
        require((root / "sdk-version.txt").read_text().strip() == policy["iosSDKVersion"],
                "wrong SDK version")
        build = (root / "sdk-build.txt").read_text().strip()
        expected = policy["sdkBuilds"].get(sdkname)
        require(bool(build) and (expected is None or build == expected), "wrong SDK build")


def native_project_product_directory(settings, leaf):
    # The native settings record identifies a selected product, not an
    # independently verified path on the original build host.
    matches = [row["buildSettings"] for row in read_json(settings)
               if row["buildSettings"].get("FULL_PRODUCT_NAME") == leaf + ".app"]
    require(len(matches) == 1, "ambiguous or missing native application settings")
    products = Path(matches[0]["TARGET_BUILD_DIR"])
    require(products.is_absolute() and ".." not in products.parts,
            "invalid native application product directory")
    return products


def sdk_evidence(case):
    return {"sdk-version.txt", "sdk-build.txt"} if installed_sdk(case) else {"sdk.nar"}


def fixed_public_sdk_matches(case, a, b):
    # Require actual validated products, not one particular product filename.
    # An installed Apple SDK has version/build evidence, not a public tree NAR.
    if "assembly" not in case["sdkDefinition"]:
        return None
    if not all(any(sha is not None for sha in hashes.values()) for _, hashes in (a, b)):
        return None
    return input_matches(a, b, ("sdk.nar",))["sdk.nar"]


def input_matches(a, b, names, *, require_all=False):
    # Raw identity records are not product hashes. Compare original bytes
    # only where both files exist. Aggregate gates require every record
    # before any comparison; per-record diagnostics retain unknowns.
    pairs = {name: (a[0] / name, b[0] / name) for name in names}
    available = {name for name, paths in pairs.items() if all(p.is_file() for p in paths)}
    if require_all and available != pairs.keys():
        return None
    return {name: equal(*paths) if name in available else None
            for name, paths in pairs.items()}


def application_input_names(case):
    required = {"tools.sha256"} | sdk_evidence(case)
    if needs_xcode(case):
        required.add("xcode.txt")
    if not installed_sdk(case):
        required.update(name + ".nar" for name in ("builder", "swift")
                        if name + "Package" in case.get("appDefinition", {}))
    if case.get("suite") == "compiler-suite":
        required.add("toolchain.cmake")
    return required


def independent_input_matches(case, a, b):
    # Compare the same declared input records used to validate applications,
    # plus host, source and the separately collected direct linker identity.
    # Paths in native checksums and CMake settings remain significant.
    names = application_input_names(case) | {
        "host.txt", "source.nar", "linker.sha256", "compiler-version.txt", "linker-version.txt",
    }
    # Reuse retained native observations, not a new driver invocation.
    # These optional diagnostics are not required input identity gates.
    if case.get("suite") == "compiler-suite":
        names.add("CMakeCache.txt")
    elif case.get("appDefinition", {}).get("kind") == "xcode-project":
        names.add("xcode-build-settings.json")
    else:
        names.add("link-driver.txt")
        names.update(f"compile-driver-{i}.txt"
                     for i, _ in enumerate(case.get("compilerDefinition", {}).get("compileSteps", [])))
    return input_matches(a, b, (name for name in sorted(names)
                                if any((root / name).is_file() for root, _ in (a, b))))


def link_environment_matches(case, a, b):
    # Validated linked outputs must also have matching destination SDK/tool
    # identities before a fixed-link-environment inference is warranted.
    if not all(hashes.get("executable") is not None for _, hashes in (a, b)):
        return None
    names = sorted(application_input_names(case) | {"linker.sha256"})
    matches = input_matches(a, b, names, require_all=True)
    return None if matches is None else all(matches.values())


def source_identity(root, manifest, definition, lock):
    key = definition.get("sourceKey")
    if key is None:
        return
    require("source.nar" in manifest, "missing upstream source NAR")
    actual = (root / "source.nar").read_text().strip()
    node = lock["nodes"][lock["root"]]["inputs"][key]
    require(actual == lock["nodes"][node]["locked"]["narHash"], "wrong locked source NAR")

def ios_target(triple):
    match = re.fullmatch(r"([A-Za-z0-9_]+)-apple-ios([0-9]+(?:\.[0-9]+)*)(-simulator)?", triple)
    require(match is not None, "invalid iOS target triple")
    arch, deployment, suffix = match.groups()
    return arch, deployment, suffix or ""


def apple_sdk_name(triple):
    return "iphonesimulator" if ios_target(triple)[2] else "iphoneos"


def inspect_unsigned(executable, triple, mode="arch"):
    arch, _, suffix = ios_target(triple)
    archs = subprocess.check_output(["llvm-lipo", "-archs", str(executable)],
                                    text=True, timeout=30).split()
    require(archs == [arch], "wrong Mach-O architecture inventory")
    headers = subprocess.check_output(
        [*MACHO_HEADERS, str(executable)], timeout=30)
    prefixes = ["OBJECT" if mode == "object" else "EXEC"]
    if mode != "object":
        prefixes.append("SIM" if suffix else "DEV")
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
    # libmagic otherwise prefers MAGIC or $HOME/.magic over its packaged
    # database. Classification must use the pinned verifier dependency.
    magic_env = {k: v for k, v in os.environ.items() if k not in ("MAGIC", "HOME")}
    magic_env["LC_ALL"] = "C"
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
                ["file", "-b", "-"], input=binary, timeout=30,
                env=magic_env).startswith(b"compiled Java class data"):
            continue
        headers = subprocess.check_output(
            [*MACHO_HEADERS, "-"],
            input=binary, timeout=30)
        require(headers.strip() and b"LC_CODE_SIGNATURE" not in headers,
                f"signed or unreadable embedded Mach-O: {member.name}")


def valid_tool_hashes(path):
    # Native sha256sum records the actual executable's absolute path.
    lines = path.read_text().splitlines()
    return bool(lines) and all(re.fullmatch(r"[0-9a-f]{64} [ *]/[^\r\n]+", line)
                               for line in lines)


def build_outcome(data):
    # Only native application build commands establish a measured rejection.
    # Site preparation, collection and evidence packaging are infrastructure.
    rc, stage = data["exit"], data["stage"]
    return {"status": ("build-failed" if stage in {"configure", "compile", "link", "build"}
                       else "unavailable") if rc else "complete",
            "stage": stage, "exit": rc}


def application(case, data):
    root, m = data["root"], data["manifest"]
    outcome = build_outcome(data)
    cmake = case.get("suite") == "compiler-suite"
    # Product names come from either the resolved plan or native CMake.
    retained = {p for p in m if p in {"main.o", "executable", "payload.tar"}
                or p.startswith("executables/")}
    if outcome["status"] == "unavailable" and not retained:
        return outcome
    required = application_input_names(case)
    require(required <= m.keys(), "missing application inputs")
    require(valid_tool_hashes(root / "tools.sha256"), "invalid application tool checksums")
    # Stable validation precedence when several input identities are invalid.
    for name in sorted(required):
        if name.endswith(".nar"):
            require(re.fullmatch(r"sha256-[A-Za-z0-9+/]{43}=", (root / name).read_text().strip()),
                    f"invalid application NAR identity: {name}")
    if needs_xcode(case):
        validate_xcode(root, read_json("xcode-policy.json"), case)
    app = case.get("appDefinition", {})
    if installed_sdk(case) and app.get("kind") == "xcode-project" and retained:
        require("xcode-build-settings.json" in m, "missing native application settings")
        native_project_product_directory(root / "xcode-build-settings.json", app["leaf"])
    if cmake:
        if data["stage"] == "configure":
            require(not retained, "products retained before native CMake inventory")
            return outcome
        require("CMakeCache.txt" in m and (root / "CMakeCache.txt").stat().st_size > 0,
                "missing native CMake cache")
        expected = {"executables/" + p for p in executable_paths(root / "cmake-reply", case["directories"])}
        completed = {"executables/" + p for p in completed_paths(root / "ninja.log")}
    else:
        expected = set(case["products"])
        completed = retained
    require(retained <= expected, "wrong retained executable inventory")
    require(retained <= completed, "uncompleted Ninja output")
    # All products are required on success; on failure validate completed
    # products independently, without inventing hashes for absent outputs.
    products = expected if not data["exit"] else expected & completed
    # The worker publishes a direct object only after compilation, and a
    # direct/project executable only after the native link/build succeeds.
    # A failed Ninja build is different: completed edges are checked above.
    stage = data["stage"]
    premature = (retained if stage in ("compile", "configure")
                 or (stage == "build" and not cmake) else
                 retained - {"main.o"} if stage == "link" else set())
    if stage == "link" and "main.o" in expected:
        products.add("main.o")
    # A direct link attempt or retained linked product needs the same
    # original linker identity. Failure must not discard the compiled object.
    link_error = None
    if "main.o" in expected and ("executable" in products or data["stage"] == "link"):
        try:
            require("linker.sha256" in m, "missing link inputs")
            require(valid_tool_hashes(root / "linker.sha256"), "invalid link inputs")
        except (OSError, ValueError) as exc:
            link_error = str(exc)
    valid, errors = {}, {}
    for product in sorted(products):
        try:
            require(product in m, "missing completed product")
            require(product not in premature, "product retained before successful native stage")
            if product == "payload.tar":
                require("executable" in valid, "payload has no validated executable")
                validate_payload(case, root)
            else:
                require(product in ("main.o", "executable") or product.startswith("executables/"),
                        "unknown declared application product")
                if product == "executable":
                    require(link_error is None, link_error)
                inspect_unsigned(root / product, case["triple"], "object" if product == "main.o" else "arch")
            valid[product] = m[product]
        except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, plistlib.InvalidFileException,
                AttributeError, IndexError, subprocess.SubprocessError) as exc:
            errors[product] = str(exc)
    if link_error is not None and data["stage"] == "link":
        errors["link-inputs"] = link_error
    if errors:
        outcome["status"] = "invalid"
        outcome["productErrors"] = errors
    outcome["sha256"] = dict.fromkeys(sorted(expected)) | valid
    return outcome


def validate_payload_symlinks(members, name):
    # Resolve against the archived tree, not the host filesystem. Expand a
    # symlink before consuming subsequent ".." components, as POSIX does.
    # Memoize resolved link destinations and reject cycles.
    resolved = {}
    active = set()

    def resolve(link):
        if link in resolved:
            return resolved[link]
        require(link not in active, "cyclic payload symlink")
        active.add(link)
        target = members[link].linkname
        require(target and not target.startswith("/"), "external payload symlink")
        parts = link.split("/")[:-1]
        for component in target.split("/"):
            if component in ("", "."):
                continue
            if component == "..":
                require(len(parts) > 1, "external payload symlink")
                parts.pop()
            else:
                parts.append(component)
                candidate = "/".join(parts)
                if candidate in members and members[candidate].issym():
                    parts = list(resolve(candidate))
        active.remove(link)
        resolved[link] = tuple(parts)
        return resolved[link]

    for path, member in members.items():
        if member.issym():
            require(resolve(path)[0] == name, "external payload symlink")


def validate_payload(case, root):
    app = case["appDefinition"]
    leaf = app["leaf"]
    # The measured product is an uncompressed archive with explicitly zeroed
    # envelope metadata, not an arbitrary tar-compatible encoding of the bundle.
    with tarfile.open(root / "payload.tar", "r:") as tar:
        entries = tar.getmembers()
        require(all(m.mtime == m.uid == m.gid == 0 for m in entries),
                "noncanonical payload timestamp or ownership")
        members = {member.name: member for member in entries}
        names = members.keys()
        require(names and len(names) == len(entries), "duplicate or empty payload")
        require(all(n and Path(n).parts and not Path(n).is_absolute() and ".." not in Path(n).parts
                    and Path(n).as_posix() == n for n in names), "unsafe payload path")
        name = leaf + ".app"
        executable = name + "/" + leaf
        require(all(Path(n).parts[0] == name for n in names), "wrong application root")
        require(members[name].isdir(), "invalid bundle root")
        # The payload is a tree, not an extraction instruction stream.
        # Inspect each original regular file once; hard links may only alias
        # such a file, and symlinks must not introduce external paths.
        for member in entries:
            require(member.isfile() or member.isdir() or member.issym() or member.islnk(),
                    "unsupported payload member type")
            require(all(parent.as_posix() in members and members[parent.as_posix()].isdir()
                        for parent in Path(member.name).parents if parent != Path(".")),
                    "non-directory payload ancestor")
            if member.islnk():
                require(member.linkname in members and members[member.linkname].isfile(),
                        "hard link has no regular payload target")
        validate_payload_symlinks(members, name)
        plist = members[name + "/Info.plist"]
        require(plist.isfile(), "nonregular Info.plist")
        require(plistlib.loads(tar.extractfile(plist).read())["CFBundleExecutable"] == leaf,
                "wrong declared executable name")
        require(not any("_CodeSignature" in Path(n).parts or Path(n).name == "embedded.mobileprovision"
                        for n in names), "signed application payload")
        inspect_bundle_members(tar, executable)
        if "main.o" in case["products"]:
            resources = {name + "/" + r["destination"] for r in app.get("resources", [])}
            require(all(p in members and members[p].isfile() for p in resources), "invalid bundle input")
            # Every actual ancestor was already checked above. Derive only
            # the exact declared inventory here, not another tree validator.
            expected = {executable, plist.name} | resources
            expected |= {p.as_posix() for member in expected for p in Path(member).parents
                         if p != Path(".")}
            require(names == expected, "wrong payload members")
        member = members[executable]
        require(member.isfile(), "payload/executable mismatch")
        # Compare the exact original bytes without allocating both full executables.
        with tar.extractfile(member) as embedded, (root / "executable").open("rb") as separate:
            require(all(chunk == separate.read(len(chunk))
                        for chunk in iter(lambda: embedded.read(1024 * 1024), b""))
                    and separate.read(1) == b"", "payload/executable mismatch")


def classic_regression(case, data):
    root = data["root"]
    report = (root / "make-recursive.txt").read_text()
    results = re.findall(r"^cwd:[ \t]+\$root/([^\n]+)\ncmd:[^\n]*\nexit:[ \t]+([0-9]+)$", report, re.MULTILINE)
    require(Counter(name for name, _ in results) == Counter(case["tests"]), "incomplete upstream Makefile inventory")
    require(all(0 <= int(status) <= 65535 for _, status in results), "invalid native wait status")
    require(data["exit"] == 0, "classic Makefile collection incomplete")
    return {"status": "complete", "exit": data["exit"]}


def llvm_configuration(root, release):
    config = (root / "llvm-config.txt").read_text().splitlines()
    require(len(config) == 7 and config[0] == release.removeprefix("llvmorg-"),
            "wrong packaged LLVM version")
    require(config[2] in ("ON", "OFF") and config[6] in ("shared", "static"),
            "wrong packaged LLVM configuration")
    return config


def llvm_package_inventory(root):
    packages = read_json(root / "llvm-tools.json")
    require(isinstance(packages, dict) and len(packages) >= 2
            and all(Path(path).is_absolute() and isinstance(info, dict)
                    and re.fullmatch(r"sha256-[A-Za-z0-9+/]{43}=", info.get("narHash", ""))
                    and type(info.get("narSize")) is int and info["narSize"] > 0
                    for path, info in packages.items()), "invalid native LLVM package inventory")
    return packages


def regression(case, data):
    root, m = data["root"], data["manifest"]
    stage = data["stage"]
    suite = case["suite"]
    require(suite in ("classic-ld64", "lit"), "unknown regression suite")
    if data["exit"] and stage != "test":
        return {"status": "unavailable", "stage": stage, "exit": data["exit"]}
    if suite == "classic-ld64":
        required = {"tools.sha256", "make-recursive.txt"}
    else:
        required = {"lit.site.cfg.py", "CMakeCache.txt", "llvm-config.txt", "llvm-tools.json"}
        if "compiler" in case:
            required.update(("clang-version.txt", "clang-resource-dir.txt"))
        if "linker" in case:
            required.add("linker-version.txt")
    if not required <= m.keys():
        return {"status": "unavailable" if data["exit"] else "invalid",
                "exit": data["exit"], "detail": "missing suite inputs"}
    if suite == "classic-ld64":
        return classic_regression(case, data)
    # Native Nix path-info records the NAR identity of every selected package,
    # including Clang or LLD; no separate linker-only checksum is necessary.
    llvm_package_inventory(root)
    llvm_configuration(root, case["source"]["release"])
    if "compiler" in case:
        require(re.search(r"\bclang version " + re.escape(case["compilerDefinition"]["release"]) + r"(?![0-9.])",
                          (root / "clang-version.txt").read_text()), "wrong Clang version")
    if "linker" in case:
        release = case["linkerDefinition"]["release"]
        require(re.search(r"\bLLD " + re.escape(release) + r"(?![0-9.])",
                          (root / "linker-version.txt").read_text()),
                "wrong packaged LLD version")
    prefix = {"llvm": "LLVM", "clang": "Clang", "lld": "lld"}[case["project"]] + " :: " + case["directory"] + "/"
    # Only actual upstream regression suites need native lit results.
    require("lit.json" in m, "missing native lit report")
    require("discovered.txt" in m, "missing native discovery")
    inventory = (root / "discovered.txt").read_text().splitlines()
    require(inventory and inventory[0] == "-- Available Tests --", "invalid native lit inventory")
    expected = Counter(line.strip() for line in inventory[1:] if line.strip())
    require(all(name.startswith(prefix) for name in expected), "unexpected discovered suite")
    # The native inventory is authoritative for both selection forms. Explicit
    # requests must also be present; discovery must not silently drop a file.
    require(case["tests"] is None or expected == Counter(prefix + name for name in case["tests"]),
            "native discovery disagrees with explicit selection")
    native_tests = read_json(root / "lit.json")["tests"]
    names = Counter(t["name"] for t in native_tests)
    require(names and all(count == 1 for count in names.values()), "empty or duplicate native tests")
    require(names == expected, "incomplete or unexpected lit suite")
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

def check_run():
    subprocess.run(["git", "diff", "--quiet", "HEAD", "--"], check=True)
    require(subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
            == os.environ["GITHUB_SHA"], "wrong checkout")
    identity = read_json(Path("run.json"))
    require(identity == {"commit": os.environ["GITHUB_SHA"], "run": os.environ["GITHUB_RUN_ID"],
                         "attempt": os.environ["GITHUB_RUN_ATTEMPT"], "plan": digest(Path("plan.json"))},
            "wrong run attempt or plan")
    return identity


def planned_cases(plan):
    cases = plan["cases"]
    definitions = {case["id"]: case for case in cases}
    shards = {case: s["id"] for s in plan["shards"] for case in s["caseIds"]}
    require(len(definitions) == len(cases)
            and len(shards) == sum(len(s["caseIds"]) for s in plan["shards"])
            and shards.keys() == definitions.keys(), "duplicate or missing planned cases")
    require(len({s["id"] for s in plan["shards"]}) == len(plan["shards"]),
            "duplicate planned shards")
    return definitions, shards


def artifact_name(shard, replica, identity, *, relink=False):
    prefix = "relink" if relink else "shard"
    return f'{prefix}-{identity["attempt"]}-{shard}-{replica}'


def measurement_name(case_id, replica):
    return f"result-{case_id}-{replica}"


def result_root(shard, case_id, replica, identity, *, relink=False):
    return Path("results") / artifact_name(shard, replica, identity, relink=relink) / measurement_name(case_id, replica)


def verified_outcome(case, data, lock):
    if data["exit"] and data["stage"] == "setup":
        return {"status": "unavailable", "stage": "setup", "exit": data["exit"]}
    source_identity(data["root"], data["manifest"], case["source"], lock)
    return (application if "ref" in case else regression)(case, data)


def main():
    identity = check_run()
    lock = read_json(Path("flake.lock"))
    plan = read_json(Path("plan.json"))
    cases = plan["cases"]
    definitions, shards = planned_cases(plan)

    def evidence_root(case, replica):
        return result_root(shards[case["id"]], case["id"], replica, identity)

    def measure(case, replica, root, origin=None):
        rc = None
        try:
            data = read_evidence(root, case, replica, identity, relink=origin is not None)
            if data is None:
                return {"status": "missing"}
            rc = data["exit"]
            outcome = verified_outcome(case, data, lock)
            if origin is not None:
                verified_relink_object(root, outcome, origin["id"], replica, products(origin, replica))
        except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError, subprocess.SubprocessError) as exc:
            outcome = {"status": "invalid", "detail": str(exc)}
            if rc is not None:
                outcome["exit"] = rc
        return outcome


    observations = {cid: {"replicas": [measure(case, r, evidence_root(case, r)) for r in (1, 2)]}
                    for cid, case in definitions.items()}
    all_measured = bool(cases) and all(
        o["status"] in ("complete", "build-failed") for row in observations.values() for o in row["replicas"])
    report = Path("report")
    report.mkdir(exist_ok=True)
    summary = {"identity": identity, "observations": observations,
               "allSelectedMeasured": all_measured, "comparisonsComplete": False}

    # Preserve the independently validated measurements even if native cmp
    # or another comparison operation subsequently fails. The same report is
    # replaced only after all comparison rows have been collected.
    result_file = report / "results.json"
    write_json(result_file, summary)

    def products(case, replica):
        return (evidence_root(case, replica),
                observations[case["id"]]["replicas"][replica - 1].get("sha256", {}))


    def product_names(case):
        # Direct and project inventories are authoritative in the plan.
        # Only native CMake suites discover their products at execution time.
        if "products" in case:
            return set(case["products"])
        return {p for o in observations[case["id"]]["replicas"] for p in o.get("sha256", {})}


    # One comparison route for individual applications and CMake-discovered products.
    differences = {}
    # Within this verification only, reuse native cmp results for the same
    # exact artifact paths. Never share results between runs or replicas by hash.
    compare_products = partial(product_matches, compare=cache(equal))
    for case in cases:
        row = observations[case["id"]]
        if "ref" not in case:
            continue
        names = product_names(case)
        a, b = products(case, 1), products(case, 2)
        row["independentMatches"] = compare_products(a, b, sorted(names), differences)
        first, second = row["replicas"]
        # A divergent native outcome or product inventory can establish a
        # reproduction problem even when no common product survives for cmp.
        measured = all(o["status"] in ("complete", "build-failed") for o in (first, second))
        # The result map also contains null entries for expected products
        # that did not survive. Equal keys do not imply equal completion.
        divergent = measured and (any(first.get(k) != second.get(k) for k in ("status", "stage", "exit"))
                                   or a[1].keys() != b[1].keys()
                                   or any((a[1][p] is None) != (b[1][p] is None) for p in a[1]))
        if divergent or any(match is False for match in row["independentMatches"].values()):
            row["independentInputMatches"] = independent_input_matches(case, a, b)
        if case["id"] != case["ref"]:
            ref = definitions[case["ref"]]
            names = sorted(names | product_names(ref))
            row["referenceMatches"] = [
                {"candidateReplica": i, "appleReplica": j,
                 "matches": compare_products(products(case, i), products(ref, j), names, differences)}
                for i in (1, 2) for j in (1, 2)
            ]

    isolation = []
    for pair in plan.get("isolationPairs", []):
        left, right = (definitions[pair[key]] for key in ("left", "right"))
        names = sorted(product_names(left) | product_names(right))
        rows = []
        for i in (1, 2):
            for j in (1, 2):
                a, b = products(left, i), products(right, j)
                # A fixed public SDK means identical verified sysroot contents,
                # not simply the same recipe or catalog name.
                sdk_equal = (fixed_public_sdk_matches(left, a, b)
                             if "sdk" not in pair["changed"] else None)
                matches = compare_products(a, b, names, differences)
                row = {"leftReplica": i, "rightReplica": j, "fixedSdkMatches": sdk_equal,
                       "matches": matches}
                if any(match is False for match in matches.values()):
                    # A catalog contrast does not establish actual input equality.
                    # Compare shared record types, not inferred fixed components.
                    inputs = application_input_names(left) & application_input_names(right)
                    inputs.add("host.txt")
                    if all("sourceKey" in case["source"] for case in (left, right)):
                        inputs.add("source.nar")
                    if all(case.get("appDefinition", {}).get("kind") == "direct" for case in (left, right)):
                        inputs.add("linker.sha256")
                    row["inputMatches"] = input_matches(a, b, sorted(inputs))
                rows.append(row)
        isolation.append(pair | {"replicas": rows})

    # These are diagnostics, never independent-build measurements.
    relink_results = {}
    for request in plan.get("relinks", []):
        dest, origin = (definitions[request[key]] for key in ("destination", "origin"))
        row = {"destination": dest["id"], "origin": origin["id"], "replicas": []}
        paths = []
        for replica in (1, 2):
            root = result_root(shards[dest["id"]], request["id"], replica, identity, relink=True)
            result = measure(dest | {"id": request["id"]}, replica, root, origin)
            paths.append((root, result.get("sha256", {})))
            row["replicas"].append(result)
        names = sorted(product_names(dest) - {"main.o"})
        row["independentRelinkMatches"] = compare_products(*paths, names, differences)
        relink_results[dest["id"], origin["id"]] = (row, paths)

    relink_comparisons = []
    for pair in plan.get("relinkPairs", []):
        left, right = (definitions[pair[key]] for key in ("left", "right"))
        names = sorted((product_names(left) | product_names(right)) - {"main.o"})
        left_relinks = relink_results[left["id"], right["id"]][1]
        right_relinks = relink_results[right["id"], left["id"]][1]
        # The same object's fresh and relinked products depend only on its
        # origin replica. Compare each exact artifact pair once, not once
        # per unrelated replica of the other object.
        left_across = [compare_products(products(left, i), right_relinks[i - 1], names, differences)
                       for i in (1, 2)]
        right_across = [compare_products(left_relinks[j - 1], products(right, j), names, differences)
                        for j in (1, 2)]
        rows = []
        for i in (1, 2):
            for j in (1, 2):
                # Compare all replica combinations, with the origin explicit.
                lown, rown = products(left, i), products(right, j)
                lfromr, rfroml = left_relinks[j - 1], right_relinks[i - 1]
                rows.append({"leftReplica": i, "rightReplica": j,
                             "leftObjectAcrossLinkers": left_across[i - 1],
                             "rightObjectAcrossLinkers": right_across[j - 1],
                             "leftLinkEnvironmentMatches": link_environment_matches(left, lown, lfromr),
                             "rightLinkEnvironmentMatches": link_environment_matches(right, rfroml, rown),
                             "leftLinkerAcrossObjects": compare_products(lown, lfromr, names, differences),
                             "rightLinkerAcrossObjects": compare_products(rfroml, rown, names, differences)})
        relink_comparisons.append(pair | {"comparisons": rows})

    if isolation:
        summary["isolationComparisons"] = isolation
    if relink_results:
        summary["sharedObjectRelinks"] = {
            r["id"]: relink_results[r["destination"], r["origin"]][0] for r in plan["relinks"]
        }
        summary["sharedObjectComparisons"] = relink_comparisons
    summary["comparisonsComplete"] = True
    write_json(result_file, summary)
    diagnose_differences(report, differences)
    if not all_measured:
        raise SystemExit("Missing, unavailable or invalid fresh evidence; inspect the report.")


if __name__ == "__main__":
    main()
