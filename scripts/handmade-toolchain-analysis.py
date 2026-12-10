"""Read-only analysis of existing build artifacts; never modify the executable."""
import csv
import hashlib
import json
import os
from pathlib import Path
import struct
import tarfile
from collections import Counter
from difflib import SequenceMatcher

out = Path("analysis")
out.mkdir(exist_ok=True)
def read_tsv(p):
    with p.open() as f:
        return list(csv.DictReader(f, delimiter="\t"))
def sha(b):
    return hashlib.sha256(b).hexdigest()
def executable(p):
    with tarfile.open(p) as f:
        return f.extractfile("handmade-ios.app/handmade-ios").read()
def macho(b):
    assert b[:4] == b"\xcf\xfa\xed\xfe", "not little-endian Mach-O 64"
    _, cpu, sub, ft, ncmd, size, flags, _ = struct.unpack_from("<8I", b)
    offset = 32
    commands, sections, segments = [], {}, {}
    uuid = None
    sym = None
    for _ in range(ncmd):
        cmd, sz = struct.unpack_from("<II", b, offset)
        assert sz >= 8 and offset + sz <= len(b)
        commands.append(hex(cmd))
        if cmd == 0x1b:
            uuid = b[offset+8:offset+24].hex()
        if cmd == 0x2:
            sym = struct.unpack_from("<4I", b, offset+8)
        if cmd == 0x19:
            name, va, vs, fo, fs, mp, ip, ns, fl = struct.unpack_from("<16s4Q4I", b, offset+8)
            name = name.rstrip(b"\0").decode()
            segments[name] = (va, vs, fo, fs)
            pos = offset + 72
            for i in range(ns):
                sn, sg, addr, size, fileoff, align, reloff, nrel, sf, r1, r2, r3 = struct.unpack_from("<16s16sQQ8I", b, pos)
                key = (sg.rstrip(b"\0").decode(), sn.rstrip(b"\0").decode())
                raw = b[fileoff:fileoff+size] if fileoff else b""
                sections["/".join(key)] = {"size": size, "hash": sha(raw), "addr": addr, "offset": fileoff, "reserved1": r1, "flags": sf}
                pos += 80
        offset += sz
    assert offset == 32 + struct.unpack_from("<I", b, 20)[0]
    return {"commands": commands, "segments": segments, "sections": sections, "symbols": sym, "uuid": uuid, "bytes": len(b)}
def score(a,b):
    sa,sb = a["sections"],b["sections"]
    keys = set(sa)|set(sb)
    contents = sum(sa.get(k,{}).get("hash") != sb.get(k,{}).get("hash") for k in keys)
    layout = sum(sa.get(k) != sb.get(k) for k in keys)
    cmd_dist = round((1-SequenceMatcher(None,a["commands"],b["commands"],autojunk=False).ratio())*100, 3)
    return contents,layout,cmd_dist,abs(a["bytes"]-b["bytes"])
target="arm64-apple-ios17.0"
native1=Path("native")/f"native-tools-{target}-1"
native2=Path("native")/f"native-tools-{target}-2"
refs={}
for route in ("default","classic"):
    p=native1/route/"payload.tar"; q=native2/route/"payload.tar"
    assert p.read_bytes()==q.read_bytes()
    refs[route]=macho(executable(p))
(out/"native-structures.json").write_text(json.dumps(refs,indent=2))
report=read_tsv(Path("full-report/results.tsv"))
compilers={}
for row in report:
    key=(row["tool"],row["target"])
    compilers[key]=(row["compiler-pair"],row["compiler-vs-apple"])
with (out/"compiler-objects.tsv").open("w") as f:
    f.write("tool\ttarget\treplicas\tvs-apple\n")
    for (tool,target_), (pair,apple) in sorted(compilers.items()):
        f.write(f"{tool}\t{target_}\t{pair}\t{apple}\n")
matches=[r for r in report if r["vs-native"]=="identical" or r["vs-classic"]=="identical"]
(out/"full-matches.json").write_text(json.dumps(matches,indent=2))
rows=[]
for a in sorted(Path("sweep").glob(f"sweep-llvm*--{target}-1")):
    b=a.with_name(a.name[:-1]+"2")
    if not b.is_dir(): continue
    tool=a.name.split("--")[0].removeprefix("sweep-")
    for p in a.glob("*/*/payload.tar"):
        q=b/p.relative_to(a)
        if not q.is_file() or p.read_bytes()!=q.read_bytes(): continue
        sdk,variant=p.relative_to(a).parts[:2]
        if not (a/sdk/"input.sha256").is_file() or not (b/sdk/"input.sha256").is_file(): continue
        if (a/sdk/"input.sha256").read_bytes()!=(b/sdk/"input.sha256").read_bytes(): continue
        actual=macho(executable(p))
        for route,ref in refs.items():
            rows.append((route,*score(actual,ref),tool,sdk,variant,actual["uuid"],ref["uuid"],str(actual["symbols"]),str(ref["symbols"])))
rows.sort()
with (out/"ranked.tsv").open("w") as f:
    f.write("reference\tsection-content-differences\tsection-layout-differences\tload-command-distance\tfile-size-difference\ttool\tsdk\tvariant\tuuid\tnative-uuid\tsymbol-table\tnative-symbol-table\n")
    for r in rows: f.write("\t".join(map(str,r))+"\n")
summary=["## Compiler object results", "~~~", (out/"compiler-objects.tsv").read_text(),"~~~", f"Full matrix native/classic matching rows: {len(matches)}",f"Reproducible ARM64 payload/reference comparisons ranked: {len(rows)}", "## Closest structural variants (diagnostic, not exact matching)"]
for route in refs:
    summary += [f"### {route}", "~~~"]+["\t".join(map(str,r[:8])) for r in [r for r in rows if r[0]==route][:12]]+["~~~"]
msg="\n".join(summary)
print(msg)
with open(os.environ["GITHUB_STEP_SUMMARY"],"a") as f: f.write(msg+"\n")
