"""Read-only original Mach-O comparison; no candidate output is modified."""
from pathlib import Path
import hashlib, json, struct, tarfile

def describe(b):
    assert b[:4] == b"\xcf\xfa\xed\xfe"
    n, size = struct.unpack_from("<II", b, 16)
    pos = 32
    ranges = []
    sections = {}
    commands = []
    for _ in range(n):
        cmd, length = struct.unpack_from("<II", b, pos)
        assert length >= 8 and pos+length <= 32+size
        commands.append((hex(cmd), length))
        if cmd == 0x1b:
            ranges.append((pos+8, pos+24, "LC_UUID"))
        if cmd == 0x32:
            ranges.append((pos+8, pos+length, "LC_BUILD_VERSION"))
        if cmd == 0x19:
            seg, va, vs, off, fs, mp, ip, ns, flags = struct.unpack_from("<16s4Q4I", b, pos+8)
            for i in range(ns):
                sn, sg, addr, length2, off2, align, reloc, nr, flags2, r1, r2, r3 = struct.unpack_from("<16s16sQQ8I", b, pos+72+80*i)
                key = sg.rstrip(b"\0").decode()+"/"+sn.rstrip(b"\0").decode()
                data = b[off2:off2+length2] if off2 else b""
                sections[key] = {"offset":off2,"size":length2,"align":align,"sha256":hashlib.sha256(data).hexdigest()}
                if off2 and length2:
                    ranges.append((off2,off2+length2,key))
        pos += length
    return ranges, sections, commands

def compare(a,b):
    ranges, sa, ca = describe(a)
    _, sb, cb = describe(b)
    diffs = []
    for i,(x,y) in enumerate(zip(a,b)):
        if x!=y:
            region=next((k for lo,hi,k in ranges if lo<=i<hi),"other")
            diffs.append({"offset":i,"native":x,"candidate":y,"region":region})
    return {"sizes":[len(a),len(b)],"overlapDifferences":len(diffs),
            "differences":diffs,"sectionsChanged":[{"name":k,"native":sa.get(k),"candidate":sb.get(k)} for k in sorted(sa.keys()|sb.keys()) if sa.get(k)!=sb.get(k)],
            "loadCommandsEqual":ca==cb}

def verified(p,manifest):
    b=p.read_bytes()
    lines=manifest.read_text().splitlines()
    if len(lines)==1:
        expected=lines[0].split()[0]
    else:
        entries={name.removeprefix("./").lstrip("*"):digest for digest,name in (line.split(maxsplit=1) for line in lines)}
        expected=entries[str(p.relative_to(manifest.parent))]
    assert hashlib.sha256(b).hexdigest()==expected,p
    return b

def payload(p):
    verified(p/"default/payload.tar",p/"default/SHA256SUMS")
    with tarfile.open(p/"default/payload.tar") as tar:
        return tar.extractfile("handmade-ios.app/handmade-ios").read()

def main():
    root=Path("inputs")
    native=[root/f"modern-native-{r}" for r in (1,2)]
    nobj=[verified(p/"main.o",p/"object.sha256") for p in native]
    nexe=[payload(p) for p in native]
    assert nobj[0]==nobj[1] and nexe[0]==nexe[1]
    assert (native[0]/"default/payload.tar").read_bytes()==(native[1]/"default/payload.tar").read_bytes()
    report={}
    for v in (19,20,21,22,23):
        paths=[root/f"modern-linux-{v}-{r}" for r in (1,2)]
        objs=[verified(p/"main.o",p/"object.sha256") for p in paths]
        exes=[payload(p) for p in paths]
        assert objs[0]==objs[1] and exes[0]==exes[1]
        assert (paths[0]/"default/payload.tar").read_bytes()==(paths[1]/"default/payload.tar").read_bytes()
        for p in paths:
            assert (p/"source-hash.txt").read_bytes()==(native[0]/"source-hash.txt").read_bytes()
            assert (p/"profile.json").read_bytes()==(native[0]/"profile.json").read_bytes()
            assert (p/"llvm-version.txt").read_text().strip()==str(v)
        result={"objectEqual":objs[0]==nobj[0],"executable":compare(nexe[0],exes[0]),
                "object":compare(nobj[0],objs[0]),
                "strictPayloadEqual":(paths[0]/"default/payload.tar").read_bytes()==(native[0]/"default/payload.tar").read_bytes()}
        report[str(v)]=result
        print("LLVM",v,"object equal",result["objectEqual"],"strict payload equal",result["strictPayloadEqual"])
        for k in ("executable","object"):
            d=result[k]
            print(k,"sizes",d["sizes"],"overlapping differences",d["overlapDifferences"])
            print("regions",sorted({x["region"] for x in d["differences"]}))
            print("changed sections",json.dumps(d["sectionsChanged"]))
            if k=="executable":
                print("outside UUID/build version",json.dumps([x for x in d["differences"] if x["region"] not in ("LC_UUID","LC_BUILD_VERSION")]))
    Path("report/modern-byte-regions.json").write_text(json.dumps(report,indent=2)+"\n")

if __name__ == "__main__":
    main()
