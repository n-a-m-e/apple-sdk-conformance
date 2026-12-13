"""Read current-run evidence without executing any artifact content."""
import hashlib
import json
from pathlib import Path
import subprocess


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
    names = sorted(p.relative_to(root).as_posix() for p in entries if p.is_file() and p != manifest_file)
    require(all(not any(c in name for c in "\\\n\r") for name in names), "unsupported evidence filename")
    expected = b"".join(subprocess.check_output(["sha256sum", "--", *["./" + n for n in names[i:i + 128]]], cwd=root)
                        for i in range(0, len(names), 128))
    require(manifest_file.read_bytes() == expected, "manifest or checksum mismatch")
    return dict(zip(names, (line[:64].decode("ascii") for line in expected.splitlines()), strict=True))


def read_evidence(root, case, replica, identity):
    if not root.exists() and not root.is_symlink():
        return None, {"status": "missing"}
    manifest = verify_manifest(root)
    require({"identity.json", "case.json", "worker.exit", "worker.log", "host.txt"} <= manifest.keys(), "missing worker identity")
    require(read_json(root / "identity.json") == identity, "wrong run attempt or plan")
    require(read_json(root / "case.json") == case | {"replica": replica}, "wrong case")
    require((root / "host.txt").stat().st_size > 0, "empty host evidence")
    rc = int((root / "worker.exit").read_text())
    require(0 <= rc <= 255, "invalid worker exit")
    return {"root": root, "manifest": manifest, "exit": rc}, {"status": "measured", "exit": rc}


def safe_read(root, case, replica, identity):
    try:
        return read_evidence(root, case, replica, identity)
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as exc:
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


def source_identity(root, manifest, definition, lock):
    key = definition.get("sourceKey")
    if key is None:
        return None
    require("source.nar" in manifest, "missing upstream source NAR")
    actual = (root / "source.nar").read_text().strip()
    node = lock["nodes"][lock["root"]]["inputs"][key]
    require(actual == lock["nodes"][node]["locked"]["narHash"], "wrong locked source NAR")
    return actual


def completed_products(failed_stage):
    """A failed command cannot establish the product of its own stage."""
    if failed_stage == "package":
        return ("main.o", "executable")
    if failed_stage in ("linker", "prepare-bundle", "link", "collect"):
        return ("main.o",)
    return ()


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
