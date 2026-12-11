"""Compare original native outputs across input metadata and context controls."""
import hashlib,json,runpy,os,struct
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
info,pair=m["info"],m["pair"]
roots=[Path(f"inputs/native-large-uuid-context-{r}") for r in (1,2)]
def stamp(b):
    u=bytearray(b[:16]);u[6]=(u[6]&15)|48;u[8]=(u[8]&63)|128
    return bytes(u)
flags=os.environ.get("UUID_FLAGS_SWEEP")=="1"
modes=("default","reproducible","reproducible-saltA","opt0","opt2","statistics","signed","signed-reproducible","classic","classic-saltA") if flags else ("default","repeat","alternate","timestamp","saltA","saltB","threads1","threads2","threads4")
def signature_domains(data,base,sig):
    # Recreate the signature hashes with UUID zeroed in memory, never on disk.
    if sig==len(data): return {}
    blob=data[sig:]
    if len(blob)<12: return {}
    magic,length,count=struct.unpack_from(">III",blob)
    if magic!=0xfade0cc0 or length>len(blob) or 12+8*count>length: return {}
    restored=bytearray(blob[:length])
    pages=[]
    for i in range(count):
        kind,off=struct.unpack_from(">II",blob,12+8*i)
        if off+40>length or struct.unpack_from(">I",blob,off)[0]!=0xfade0c02: continue
        size=struct.unpack_from(">I",blob,off+4)[0]
        hash_offset=struct.unpack_from(">I",blob,off+16)[0]
        ncode,limit=struct.unpack_from(">II",blob,off+28)
        hashsize,hashtype,platform,page_exp=struct.unpack_from(">4B",blob,off+36)
        if off+size>length or limit!=sig or hashtype not in (2,3) or hashsize not in (20,32) or not 1<=page_exp<=20: continue
        width=1<<page_exp
        if ncode!=(limit+width-1)//width or hash_offset+ncode*hashsize>size: continue
        values=[hashlib.sha256(base[j:j+width]).digest()[:hashsize] for j in range(0,limit,width)]
        restored[off+hash_offset:off+hash_offset+ncode*hashsize]=b"".join(values)
        pages.append((off,size,b"".join(values)))
    result={"actual-signature":blob[:length]}
    if pages:
        result["zero-uuid-signature"]=bytes(restored)
        for i,(off,size,values) in enumerate(pages):
            result[f"zero-uuid-codedirectory-{i}"]=bytes(restored[off:off+size])
            result[f"zero-uuid-codehashes-{i}"]=values
    return result
rows=[]
for n in (462,463,464):
    ds=[p/f"symbols{n}" for p in roots]
    originals=[(p/"original").read_bytes() for p in ds]
    assert originals[0]==originals[1]
    objects=[(p/"main.o").read_bytes() for p in ds]
    assert objects[0]==objects[1]
    assert all(hashlib.sha256(obj).hexdigest()==(p/"object.sha256").read_text().split()[0] for obj,p in zip(objects,ds))
    default=pair([p/"default/fixture" for p in ds])
    orig=originals[0]
    for mode in modes:
        paths=[p/mode for p in ds]
        exits=[int((p/"link.exit").read_text()) for p in paths]
        row={"symbols":n,"mode":mode,"exits":exits,"originalEqual":default==orig}
        if exits==[0,0]:
            values=[m["verified"](p/"fixture") for p in paths]
            row["replicasEqual"]=values[0]==values[1]
            uid,off,_,_,sig=info(values[0])
            base=values[0][:off]+bytes(16)+values[0][off+16:sig]
            uid0,off0,_,_,sig0=info(default)
            baseline=default[:off0]+bytes(16)+default[off0+16:sig0]
            row.update(bytes=len(values[0]),hashDomainBytes=sig,tools=info(values[0])[2],sameOutsideUuid=base==baseline,uuidChanged=uid!=uid0)
            salt=b"uuid-control-A" if mode in ("saltA","reproducible-saltA","classic-saltA") else b"uuid-control-B" if mode=="saltB" else b""
            hits=[]
            for width in (4096,8192,16384,32768,65536,131072):
                digests=b"".join(hashlib.sha256(base[i:i+width]).digest() for i in range(0,len(base),width))
                for label,payload in (("classic-context",b"/fixture"+salt+digests),("context-after",b"/fixture"+digests+salt),("context-before",salt+b"/fixture"+digests)):
                    if stamp(hashlib.sha256(payload).digest())==uid: hits.append([width,label])
            if flags:
                for domain,body in {"unsigned-domain":base,**signature_domains(values[0],base,sig)}.items():
                    for name,material in (("raw",body),("sha256",hashlib.sha256(body).digest())):
                        if stamp(hashlib.sha256(b"/fixture"+salt+material).digest())==uid: hits.append([domain,name])
            row["hypotheses"]=hits
        rows.append(row);print(json.dumps(row),flush=True)
assert all(r.get("replicasEqual") for r in rows if r["mode"]=="default")
Path("report").mkdir(exist_ok=True)
Path("report/native-context.json").write_text(json.dumps(rows,indent=2)+"\n")
