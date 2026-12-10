"""Read-only native UUID diagnostics, based on ld64-957.1 OutputFile.cpp.

The public algorithm hashes the output leaf path (including its preceding
slash, if present), optional build context, then the original output
buffer before its UUID field is populated. It uses SHA-256 and sets the
RFC4122 version and variant bits. No output file is changed or generated.
See https://github.com/apple-oss-distributions/ld64/blob/ld64-957.1/src/ld/OutputFile.cpp
"""
import hashlib
import json
import os
from pathlib import Path
import struct
import tarfile
import difflib
out=Path("diagnostics"); out.mkdir(exist_ok=True)
def unpack(path):
    with tarfile.open(path) as t:
        return t.extractfile("handmade-ios.app/handmade-ios").read()
def inspect(b):
    assert b[:4]==b"\xcf\xfa\xed\xfe"
    n=struct.unpack_from("<I",b,16)[0]
    off=32; uuid=None; uoff=None; cmds=[]; sections={}; segments={}
    for _ in range(n):
        cmd,sz=struct.unpack_from("<II",b,off)
        cmds.append((hex(cmd),sz))
        if cmd==0x1b: uuid=b[off+8:off+24]; uoff=off+8
        if cmd==0x19:
            name,va,vs,fo,fs,mp,ip,ns,fl=struct.unpack_from("<16s4Q4I",b,off+8)
            name=name.rstrip(b"\0").decode()
            segments[name]=[va,vs,fo,fs]
            pos=off+72
            for _ in range(ns):
                sn,sg,addr,size,fo,al,ro,nr,flags,r1,r2,r3=struct.unpack_from("<16s16sQQ8I",b,pos)
                k=sg.rstrip(b"\0").decode()+"/"+sn.rstrip(b"\0").decode()
                raw=b[fo:fo+size] if fo else b""
                sections[k]={"size":size,"addr":addr,"offset":fo,"reserved1":r1,"sha256":hashlib.sha256(raw).hexdigest(),"prefix":raw[:96].hex()}
                pos+=80
        off+=sz
    assert uuid is not None
    return uuid,uoff,{"commands":cmds,"sections":sections,"segments":segments}
def computed(buf,offset,prefix,algorithm):
    # Feed zero bytes for the UUID region to the hash without changing any
    # byte of the original executable, even in memory.
    h=hashlib.new(algorithm)
    for piece in (prefix,buf[:offset],bytes(16),buf[offset+16:]): h.update(piece)
    d=bytearray(h.digest()[:16])
    d[6]=(d[6]&0x0f)|0x30
    d[8]=(d[8]&0x3f)|0x80
    return bytes(d)
targets=("arm64-apple-ios17.0","x86_64-apple-ios17.0-simulator")
lines=["target\troute\tactual UUID\tpublic SHA256 algorithm\tother tested prefixes/algorithms"]
for target in targets:
    a=Path("native")/f"native-tools-{target}-1"
    b=Path("native")/f"native-tools-{target}-2"
    for route in ("default","classic","open-ld64"):
        p=a/route/"payload.tar"; q=b/route/"payload.tar"
        assert p.read_bytes()==q.read_bytes()
        exe=unpack(p); uid,off,info=inspect(exe)
        matches=[f"{alg}:{prefix.decode() or '(none)'}" for alg in ("sha256","md5") for prefix in (b"/handmade-ios",b"handmade-ios",b"") if computed(exe,off,prefix,alg)==uid]
        status="identical" if "sha256:/handmade-ios" in matches else "different"
        lines.append("\t".join([target,route,uid.hex(),status,", ".join(matches) or "none"]))
        (out/f"{target}-{route}.json").write_text(json.dumps(info,indent=2))
msg="\n".join(lines); print(msg); (out/"uuid-results.tsv").write_text(msg+"\n")
target=targets[0]
ref=unpack(Path("native")/f"native-tools-{target}-1/default/payload.tar")
_,_,ri=inspect(ref)
a=Path("sweep")/f"sweep-llvm21--{target}-1"
b=Path("sweep")/f"sweep-llvm21--{target}-2"
p=a/"minidarwin/original-binder-absent/payload.tar"
q=b/"minidarwin/original-binder-absent/payload.tar"
assert p.read_bytes()==q.read_bytes()
_,_,ci=inspect(unpack(p))
details=[]
for k in sorted(set(ri["sections"])|set(ci["sections"])):
    x,y=ri["sections"].get(k),ci["sections"].get(k)
    if x!=y:
        details.append({"section":k,"native":x,"candidate":y})
for name in ("commands","segments"):
    if ri[name]!=ci[name]: details.append({"field":name,"native":ri[name],"candidate":ci[name]})
(out/"minidarwin-llvm21-differences.json").write_text(json.dumps(details,indent=2))
print("=== MiniDarwin LLVM21 exact differing sections and load commands ===")
for item in details:
    if "section" in item:
        x,y=item["native"],item["candidate"]
        print(item["section"],"native size",x and x["size"],"candidate size",y and y["size"],"same contents",bool(x and y and x["sha256"]==y["sha256"]))
    else:
        print(item["field"],"native",item["native"],"candidate",item["candidate"])
print("=== Older compiler actual errors (ARM64 first replica) ===")
for v in (17,18,19,20):
    p=Path("sweep")/f"sweep-llvm{v}--{target}-1/compile.log"
    if p.is_file():
        content=p.read_text(errors="replace")
        print(f"LLVM {v}:",content[:3000])
        (out/f"llvm{v}-compile.log").write_text(content)
with open(os.environ["GITHUB_STEP_SUMMARY"],"a") as f:
    f.write("## Native UUID read-only comparison\n~~~\n"+msg+"\n~~~\n")
    f.write("## MiniDarwin LLVM21 precise structural differences\n~~~\n"+json.dumps(details,indent=2)+"\n~~~\n")
