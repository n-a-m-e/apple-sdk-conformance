"""Compare pinned native UUID controls using existing hypotheses and report original bytes only."""
import csv
import hashlib
import json
from pathlib import Path
import runpy
import struct
import uuid

tools = runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
info, unpack, matches, extended = (tools[k] for k in ("info", "unpack", "matches", "extended"))
root = Path("inputs")
out = Path("report")
out.mkdir(exist_ok=True)

def verified_probe(p):
    data = p.read_bytes()
    assert hashlib.sha256(data).hexdigest() == (p.parent / "output.sha256").read_text().split()[0], p
    return data

def pair(a, b):
    assert a == b, "independent native outputs disagree"
    return a

def extra(b, name):
    # Distinguish leaf salting at the outer hash from salting each chunk,
    # and zero versus omit UUID bytes. No candidate executable is emitted.
    uid, offset, _, _, sig = info(b)
    if uid is None:
        return []
    hits = []
    for region, data in (
        ("zero", b[:offset] + bytes(16) + b[offset+16:sig]),
        ("omit", b[:offset] + b[offset+16:sig]),
    ):
        for page in (4096, 8192, 16384, 32768, 65536):
            chunks = [data[i:i+page] for i in range(0, len(data), page)]
            for salt_name, salt in (("leaf", name), ("slash-leaf", b"/"+name), ("slash-leaf-nul", b"/"+name+b"\0")):
                for inner_salt in (b"", salt):
                    for outer_salt in (b"", salt):
                        h = hashlib.sha256(outer_salt + b"".join(hashlib.sha256(inner_salt+c).digest() for c in chunks)).digest()
                        value = bytearray(h[:16])
                        value[6] = (value[6]&15)|48
                        value[8] = (value[8]&63)|128
                        if bytes(value) == uid:
                            hits.append((region, page, salt_name, bool(inner_salt), bool(outer_salt)))
    return hits

rows = []
def record(label, b, name):
    uid, _, tool_versions, _, _ = info(b)
    m = matches(b, name)
    e = extended(b, name)
    x = extra(b, name)
    row = {"sample": label, "bytes": len(b), "sha256": hashlib.sha256(b).hexdigest(),
           "uuid": str(uuid.UUID(bytes=uid)) if uid else None, "tools": tool_versions,
           "pageMatches": m, "extendedMatches": e, "saltedChunkMatches": x}
    rows.append(row)
    print(label, "UUID", row["uuid"], "page matches", m, "extended count", len(e), "salted chunk matches", x)
    return row

a, b = root/"modern-native-1", root/"modern-native-2"
assert (a/"default/payload.tar").read_bytes() == (b/"default/payload.tar").read_bytes()
record("arm64/default", pair(unpack(a/"default/payload.tar"), unpack(b/"default/payload.tar")), b"handmade-ios")
for variant in ("same-path", "repeat-path", "other-directory", "other-leaf", "headerpad-small", "headerpad-large", "optimized-object", "optimized-repeat"):
    p, q = a/"probes"/variant/"output", b/"probes"/variant/"output"
    record("arm64/"+variant, pair(verified_probe(p), verified_probe(q)), b"handmade-other" if variant=="other-leaf" else b"handmade-ios")
x, y = root/"sim-native-1"/"default/payload.tar", root/"sim-native-2"/"default/payload.tar"
assert x.read_bytes() == y.read_bytes()
record("x86_64/positive-control", pair(unpack(x), unpack(y)), b"handmade-ios")
arm = [r for r in rows if r["sample"].startswith("arm64/")]
common = {}
for key in ("pageMatches", "extendedMatches", "saltedChunkMatches"):
    common[key] = sorted(set.intersection(*(set(r[key]) for r in arm)))
report = {"schemaVersion": 1, "qualification": False, "samples": rows, "commonARM64Hypotheses": common}
(out/"uuid-hypotheses.json").write_text(json.dumps(report, indent=2)+"\n")
print("Common ARM64 hypotheses:", common)
# Existing x86 fixture report, not an iOS simulator application match.
with (root/"layout-report"/"byte-differences.tsv").open() as f:
    diff = list(csv.DictReader(f, delimiter="\t"))
assert len(diff) == 27, "incomplete fixture matrix"
print("Original x86 fixture differences:")
for row in diff:
    print("\t".join(row.values()))
