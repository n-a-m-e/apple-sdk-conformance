"""Verify recovered salt handling and test signed domains from archived native pairs."""
import hashlib,json,runpy,struct
from pathlib import Path
m=runpy.run_path("scripts/inspect-uuid-domain-controls.py")
info,pair=m["info"],m["pair"]
sha=lambda b:hashlib.sha256(b).digest()
def stamp(d):
    b=bytearray(d[:16]);b[6]=(b[6]&15)|48;b[8]=(b[8]&63)|128
    return bytes(b)
def inner(b,mode):
    if mode=="whole":return sha(b)
    return sha(b"".join(sha(b[i:i+16384]) for i in range(0,len(b),16384)))
rows=[]
for n in (462,463,464):
    for cohort,modes in (("context",("default","saltA","saltB")),("flags",("signed","signed-reproducible"))):
        for mode in modes:
            b=pair([Path(f"inputs/{cohort}-{r}/symbols{n}/{mode}/fixture") for r in (1,2)])
            uid,off,_,_,sig=info(b)
            raw=b[:off]+bytes(16)+b[off+16:sig]
            salt={"saltA":b"uuid-control-A","saltB":b"uuid-control-B"}.get(mode,b"")
            domains={"unsigned-prefix":raw}
            if sig<len(b):
                domains["zero-signature"]=raw+bytes(len(b)-sig)
                domains["actual-signature"]=raw+b[sig:]
                # Check whether linker's reservation or signature command fields
                # are still zero when the UUID is measured.
                pos=32
                for _ in range(struct.unpack_from("<I",raw,16)[0]):
                    cmd,size=struct.unpack_from("<II",raw,pos)
                    if cmd==0x1d:
                        domains["zero-signature-fields"]=raw[:pos+8]+bytes(8)+raw[pos+16:]
                        domains["zero-signature-fields-full"]=domains["zero-signature-fields"]+bytes(len(b)-sig)
                        domains["zero-signature-command"]=raw[:pos]+bytes(size)+raw[pos+size:]
                    pos+=size
                # Distinguish the threshold for the prefix from final file size.
                domains["prefix-aligned16k"]=raw.ljust((len(raw)+16383)//16384*16384,b"\0")
            hits=[]
            for name,data in domains.items():
                for method in ("whole","nested16k"):
                    if stamp(sha(b"/fixture"+salt+inner(data,method)))==uid:hits.append([name,method])
            row={"symbols":n,"cohort":cohort,"mode":mode,"bytes":len(b),"prefixBytes":sig,"matches":hits}
            rows.append(row);print(json.dumps(row),flush=True)
assert all(["unsigned-prefix","whole" if r["bytes"]<32768 else "nested16k"] in r["matches"] for r in rows if r["cohort"]=="context"),"Recovered salt formula failed"
Path("report").mkdir(exist_ok=True)
Path("report/uuid-salt-signed.json").write_text(json.dumps(rows,indent=2)+"\n")
