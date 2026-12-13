"""Read current-run evidence without executing any artifact content."""
import hashlib
import json
from pathlib import Path
import re
import subprocess


def read_json(path):
    return json.loads(path.read_text())


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def verify_manifest(root, filename="SHA256SUMS"):
    require(root.is_dir() and not root.is_symlink(), "nonregular evidence directory")
    require(not any(parent.is_symlink() for parent in root.parents), "symlink evidence parent")
    manifest_file = root / filename
    require(manifest_file.is_file() and not manifest_file.is_symlink(), "missing or nonregular manifest")
    manifest = {}
    for line in manifest_file.read_text().splitlines():
        match = re.fullmatch(r"([0-9a-f]{64}) [ *](.+)", line)
        require(match is not None, "invalid manifest record")
        h, n = match.groups()
        n = n.removeprefix("./")
        relative = Path(n)
        require(n not in manifest and not relative.is_absolute() and ".." not in relative.parts
                and n == relative.as_posix() and n != filename, "unsafe or duplicate manifest path")
        p = root / relative
        require(p.is_file() and not p.is_symlink() and not any(parent.is_symlink() for parent in p.parents),
                "nonregular evidence")
        require(digest(p) == h, f"checksum mismatch: {n}")
        manifest[n] = h
    entries = list(root.rglob("*"))
    require(all(not p.is_symlink() and (p.is_file() or p.is_dir()) for p in entries), "nonregular evidence tree")
    require(set(manifest) == {str(p.relative_to(root)) for p in entries if p.is_file() and p != manifest_file},
            "incomplete manifest")
    return manifest


def read_evidence(root, case, replica, identity):
    if not root.exists() and not root.is_symlink():
        return None, {"status": "missing"}
    manifest = verify_manifest(root)
    require({"identity.json", "case.json", "worker.exit", "host.txt"} <= manifest.keys(), "missing worker identity")
    require(read_json(root / "identity.json") == identity, "wrong run attempt or plan")
    require(read_json(root / "case.json") == case | {"replica": replica}, "wrong case")
    require((root / "host.txt").stat().st_size > 0, "empty host evidence")
    rc = int((root / "worker.exit").read_text())
    require(0 <= rc <= 255, "invalid worker exit")
    return {"root": root, "manifest": manifest, "exit": rc}, {"status": "measured", "exit": rc}


def safe_read(root, case, replica, identity):
    try:
        return read_evidence(root, case, replica, identity)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        return None, {"status": "invalid", "detail": str(exc)}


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


def outcome_matches(a, b):
    """Compare observed outcomes, not inferred stability or qualification."""
    measured = {"complete", "build-failed"}
    known = a["status"] in measured and b["status"] in measured
    result = {
        "statusEqual": a["status"] == b["status"] if known else None,
        "exitEqual": a["exit"] == b["exit"] if known and "exit" in a and "exit" in b else None,
        "stageEqual": a["stage"] == b["stage"] if known and "stage" in a and "stage" in b else None,
    }
    if "tests" in a or "tests" in b:
        first, second = a.get("tests", {}), b.get("tests", {})
        # Unpartitioned reports already prove discovery == executed inventory.
        # Partitioned reports additionally carry the full discovery inventory.
        inventories_known = (a["status"] == b["status"] == "complete"
                             and "tests" in a and "tests" in b)
        result["inventoryEqual"] = (
            set(a.get("inventory", first)) == set(b.get("inventory", second))
            if inventories_known else None)
        result["selectedTestsEqual"] = (
            first.keys() == second.keys() if inventories_known else None)
        result["testsEqual"] = {
            t: first[t] == second[t] if t in first and t in second else None
            for t in sorted(first.keys() | second.keys())
        }
    return result


def equality_groups(entries):
    """Group validated original products by digest, confirming each with cmp."""
    groups = {}
    for label, artifact, product in entries:
        if artifact is None or product not in artifact["manifest"]:
            continue
        checksum = artifact["manifest"][product]
        path = Path(artifact["root"]) / product
        if checksum not in groups:
            groups[checksum] = (path, [])
        representative, members = groups[checksum]
        require(equal(representative, path), "digest collision or changed product")
        members.append(label)
    return [{"sha256": h, "members": members} for h, (_, members) in sorted(groups.items())]


def source_identity(root, manifest, definition, filename="source.json"):
    if "source" not in definition:
        return None
    require(filename in manifest, "missing upstream source record")
    record = read_json(root / filename)
    require(record["uri"] == definition["source"], "wrong source URI")
    require(re.fullmatch(r"sha256-[A-Za-z0-9+/]{43}=", record["hash"]) is not None,
            "invalid source NAR hash")
    if "sourceNarHash" in definition:
        require(record["hash"] == definition["sourceNarHash"], "wrong pinned source NAR")
    return record["hash"]


def completed_products(failed_stage):
    """A failed command cannot establish the product of its own stage."""
    if failed_stage == "package":
        return ("main.o", "executable")
    if failed_stage in ("linker", "prepare-bundle", "link"):
        return ("main.o",)
    return ()


def all_matches(values):
    """False if any measured comparison differs; null if evidence is incomplete."""
    values = list(values)
    if False in values:
        return False
    return True if values and all(value is True for value in values) else None


def reference_reproduced(outcomes, matches):
    """Only a measured difference establishes non-reproducibility."""
    if all_matches(matches.values()) is False:
        return False
    if not all(o["status"] == "complete" and o["exit"] == 0
               and o.get("buildExit", 0) == 0 for o in outcomes):
        return None
    return all_matches(matches.values())


def complete_partitions(outcomes):
    """Validate the union of native lit partitions; never select tests here."""
    if not outcomes or any(o.get("status") != "complete" or "inventory" not in o for o in outcomes):
        return False
    inventory = set(outcomes[0]["inventory"])
    seen = set()
    for outcome in outcomes:
        tests = set(outcome["tests"])
        if set(outcome["inventory"]) != inventory or not tests or seen & tests:
            return False
        seen.update(tests)
    return bool(inventory) and seen == inventory
