"""Read-only comparison of UUIDs as symbol/string/export data changes."""
import json,runpy,struct
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,hypotheses=m["pair"],m["hypotheses"]
root=Path("inputs")
a,b=(root/f"native-uuid-linkedit-{r}" for r in (1,2))
for name in ("xcode.txt","linker.txt"):
    assert (a/name).read_bytes()==(b/name).read_bytes()
rows=[]
for lane in ("arm64-ios-simulator","x86_64-ios-simulator"):
    for n in (0,100,500,900,1300,1800,2500):
        kind=f"symbols{n}"
        assert (a/f"{kind}.s").read_bytes()==(b/f"{kind}.s").read_bytes()
        for name in ("main.o","profile.txt","sdk-build.txt"):
            assert (a/lane/kind/name).read_bytes()==(b/lane/kind/name).read_bytes()
        data=pair([r/lane/kind/"default/fixture" for r in (a,b)])
        segments={}
        pos=32
        for _ in range(struct.unpack_from("<I",data,16)[0]):
            cmd,length=struct.unpack_from("<II",data,pos)
            if cmd==0x19:
                name,va,vs,fo,fs=struct.unpack_from("<16s4Q",data,pos+8)
                segments[name.rstrip(b"\0").decode()]=dict(offset=fo,size=fs)
            pos+=length
        hits=hypotheses(data)
        row=dict(lane=lane,symbols=n,fileBytes=len(data),segments=segments,matches=hits)
        rows.append(row)
        print(lane,n,"file",len(data),"segments",segments,"match",bool(hits),"hypotheses",hits)
assert len(rows)==14
print("Small files matched:",sum(bool(r["matches"]) for r in rows if r["fileBytes"]<32768),"of",sum(r["fileBytes"]<32768 for r in rows))
print("Large files matched:",sum(bool(r["matches"]) for r in rows if r["fileBytes"]>=32768),"of",sum(r["fileBytes"]>=32768 for r in rows))
Path("report").mkdir(exist_ok=True)
Path("report/uuid-linkedit-boundary.json").write_text(json.dumps(rows,indent=2)+"\n")
