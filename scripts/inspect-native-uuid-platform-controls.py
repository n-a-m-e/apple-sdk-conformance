"""Analyze native UUIDs across architecture and platform, with exact paired originals."""
from pathlib import Path
import hashlib, json, runpy, struct, uuid

tools=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
info, matches=tools["info"],tools["matches"]
root=Path("inputs")
a,b=(root/f"native-uuid-platform-{r}" for r in (1,2))
for f in ("xcode.txt","linker.txt","fixture.s"):
    assert (a/f).read_bytes()==(b/f).read_bytes()
rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator","arm64-macos","x86_64-macos"):
    for f in ("main.o","profile.txt","sdk-build.txt"):
        assert (a/lane/f).read_bytes()==(b/lane/f).read_bytes(),(lane,f)
    for mode in ("default","pad10000","pad20000"):
        outputs=[]
        for rep in (a,b):
            d=rep/lane/mode
            data=(d/"fixture").read_bytes()
            assert hashlib.sha256(data).hexdigest()==(d/"SHA256SUMS").read_text().split()[0],d
            outputs.append(data)
        assert outputs[0]==outputs[1],(lane,mode)
        data=outputs[0]
        uid,off,versions,commands,sig=info(data)
        assert uid is not None
        enc=None
        pos=32
        for _ in range(struct.unpack_from("<I",data,16)[0]):
            cmd,size=struct.unpack_from("<II",data,pos)
            if cmd in (0x21,0x2c):
                enc=struct.unpack_from("<III",data,pos+8)
            pos+=size
        row={"lane":lane,"mode":mode,"bytes":len(data),"uuid":str(uuid.UUID(bytes=uid)),
             "sha256":hashlib.sha256(data).hexdigest(),"linkerTools":versions,
             "encryption":enc,"pageMatches":matches(data,b"fixture")}
        rows.append(row)
        print(lane,mode,"bytes",len(data),"encryption",enc,"UUID",row["uuid"],"matches",row["pageMatches"])
for lane in sorted({r["lane"] for r in rows}):
    common=set.intersection(*(set(r["pageMatches"]) for r in rows if r["lane"]==lane))
    print("Common hypotheses",lane,sorted(common))
Path("report").mkdir(exist_ok=True)
Path("report/native-platform-uuid.json").write_text(json.dumps(rows,indent=2)+"\n")
