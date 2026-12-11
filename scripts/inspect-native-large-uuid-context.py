"""Compare original native outputs across input metadata and context controls."""
import hashlib,json,runpy
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
info,pair=m["info"],m["pair"]
roots=[Path(f"inputs/native-large-uuid-context-{r}") for r in (1,2)]
def stamp(b):
    u=bytearray(b[:16]);u[6]=(u[6]&15)|48;u[8]=(u[8]&63)|128
    return bytes(u)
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
    for mode in ("default","repeat","alternate","timestamp","saltA","saltB","threads1","threads2","threads4"):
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
            row.update(bytes=len(values[0]),sameOutsideUuid=base==baseline,uuidChanged=uid!=uid0)
            salt={"saltA":b"uuid-control-A","saltB":b"uuid-control-B"}.get(mode,b"")
            hits=[]
            for width in (4096,8192,16384,32768,65536,131072):
                digests=b"".join(hashlib.sha256(base[i:i+width]).digest() for i in range(0,len(base),width))
                for label,payload in (("classic-context",b"/fixture"+salt+digests),("context-after",b"/fixture"+digests+salt),("context-before",salt+b"/fixture"+digests)):
                    if stamp(hashlib.sha256(payload).digest())==uid: hits.append([width,label])
            row["hypotheses"]=hits
        rows.append(row);print(json.dumps(row),flush=True)
assert all(r.get("replicasEqual") for r in rows if r["mode"]=="default")
Path("report").mkdir(exist_ok=True)
Path("report/native-context.json").write_text(json.dumps(rows,indent=2)+"\n")
