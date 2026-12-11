"""Check the report-only archive contract and extract no other files."""
import hashlib
import json
from pathlib import Path
import re
import sys
import tarfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(path, dest):
    require(not dest.exists(), "Destination already exists")
    with tarfile.open(path, "r:") as archive:
        files = {}
        for member in archive.getmembers():
            name = member.name.removeprefix("./")
            if member.isdir():
                require(name in (".", "reports") or re.fullmatch(r"reports/[a-z0-9-]+", name), "Unexpected directory")
                continue
            require(member.isfile() and name not in files and
                    (name in ("sources.json", "artifact-identities.json", "SHA256SUMS") or
                     re.fullmatch(r"reports/[a-z0-9-]+/(?:report\.tsv|handmade-mold-content-uuid\.json|metadata-route-comparison\.json)", name)), "Unexpected archive member")
            require(member.size <= 16 * 1024 * 1024, "Report too large")
            files[name] = archive.extractfile(member).read()
    rows = json.loads(files["sources.json"])
    artifacts = json.loads(files["artifact-identities.json"])
    expected = {"sources.json", "artifact-identities.json", "SHA256SUMS"}
    require(isinstance(rows, list) and rows, "Empty source registry")
    ids = set()
    for row in rows:
        ident = row["id"]
        format=row.get("format","tsv")
        filename=row["file"]
        require(re.fullmatch(r"[a-z0-9-]+", ident) and ident not in ids and
                (format,filename) in {("tsv","report.tsv"),("json-rows","handmade-mold-content-uuid.json"),("json-rows","metadata-route-comparison.json")},
                "Invalid report identity")
        ids.add(ident)
        require(re.fullmatch(r"[0-9]+", row["run"]) and re.fullmatch(r"[a-f0-9]{40}", row["commit"]),
                "Invalid source pin")
        name = f"reports/{ident}/{filename}"
        expected.add(name)
        if format=="tsv":
            require(files[name].splitlines()[0].decode() == row["header"], "Report header differs")
        else:
            data=json.loads(files[name])
            keys=row["requiredKeys"]
            require(isinstance(keys,list) and keys and all(isinstance(k,str) for k in keys), "Invalid JSON schema")
            require(isinstance(data,list) and data and all(isinstance(item,dict) and set(keys)<=item.keys() for item in data), "Invalid JSON report rows")
        found = [a for a in artifacts if a["run"] == row["run"] and a["name"] == row["artifact"]]
        require(len(found) == 1 and type(found[0]["id"]) is int and found[0]["id"] > 0
                and re.fullmatch(r"sha256:[a-f0-9]{64}", found[0]["digest"]), "Missing original ZIP identity")
    require(set(files) == expected, "Unexpected or missing report files")
    require({(a["run"], a["name"]) for a in artifacts} == {(r["run"], r["artifact"]) for r in rows}
            and len(artifacts) == len({a["id"] for a in artifacts}), "Unexpected source ZIP identities")
    checks = {}
    for line in files["SHA256SUMS"].decode().splitlines():
        digest, name = line.split("  ", 1)
        name = name.removeprefix("./")
        require(name not in checks and re.fullmatch(r"[a-f0-9]{64}", digest), "Invalid checksum record")
        checks[name] = digest
    require(set(checks) == expected - {"SHA256SUMS"}, "Incomplete checksum coverage")
    for name, digest in checks.items():
        require(hashlib.sha256(files[name]).hexdigest() == digest, f"Report digest mismatch: {name}")
    dest.mkdir(parents=True, exist_ok=False)
    for name, data in files.items():
        target = dest / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    print(f"Verified {len(rows)} report-only source records; no raw build qualification")


if __name__ == "__main__":
    verify(Path(sys.argv[1]), Path(sys.argv[2]))
