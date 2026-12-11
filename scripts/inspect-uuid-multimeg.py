"""Strict native large-domain holdout. Only computes expected UUIDs in memory."""
import hashlib,json,runpy,struct
from pathlib import Path
u=runpy.run_path("scripts/handmade-mold-uuid.py")
sha=lambda b:hashlib.sha256(b).digest()
def checked(p,manifest="SHA256SUMS"):
    b=p.read_bytes();assert sha(b).hex()==(p.parent/manifest).read_text().split()[0],p
    return b
rows=[]
for lane in ("arm64-ios","x86_64-ios-simulator"):
    for size in (2097152,8388608,16777216):
        bases=[Path(f"inputs/native-uuid-multimeg-{r}/{lane}/size{size}") for r in (1,2)]
        a,b=[checked(p/"main.o","object.sha256") for p in bases]
        assert a==b
        expected_data=sha(b"".join(sha(b"uuid-page-control"+struct.pack("<Q",i))*512 for i in range(size//16384))).hex()
        assert all((p/"data.sha256").read_text().strip()==expected_data for p in bases)
        for mode in ("unsigned","signed"):
            a,b=[checked(p/mode/"fixture") for p in bases]
            assert a==b
            uid,off,_,_,sig=u["info"](a)
            assert uid is not None and (sig<len(a))==(mode=="signed")
            # Independently verify the embedded nonconstant source payload.
            pos=32;found=False
            for _ in range(struct.unpack_from("<I",a,16)[0]):
                cmd,cs=struct.unpack_from("<II",a,pos)
                if cmd==0x19:
                    ns=struct.unpack_from("<I",a,pos+64)[0]
                    for j in range(ns):
                        at=pos+72+80*j
                        if a[at:at+16].rstrip(b"\0")==b"__const":
                            length,offset=struct.unpack_from("<QI",a,at+40)
                            if length==size:
                                assert sha(a[offset:offset+length]).hex()==expected_data
                                found=True
                pos+=cs
            assert found
            raw=a[:off]+bytes(16)+a[off+16:sig]+bytes(len(a)-sig)
            leaves=[sha(raw[i:i+16384]) for i in range(0,len(raw),16384)]
            h=bytearray(sha(b"/fixture"+sha(b"".join(leaves)))[:16])
            h[6]=(h[6]&15)|48;h[8]=(h[8]&63)|128
            row={"lane":lane,"payloadBytes":size,"mode":mode,"bytes":len(a),"chunks":len(leaves),"distinctChunkDigests":len(set(leaves)),"uuidMatches":bytes(h)==uid}
            rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==12
Path("report").mkdir(exist_ok=True)
Path("report/uuid-multimeg.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Multimegabyte native UUID matches",sum(r["uuidMatches"] for r in rows),"of",len(rows))
assert all(r["uuidMatches"] for r in rows)
