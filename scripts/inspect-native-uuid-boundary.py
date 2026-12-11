"""Locate reproducible UUID hash-domain transitions across original file sizes."""
import json,runpy,struct
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,hypotheses=m["pair"],m["hypotheses"]
root=Path("inputs")
a,b=(root/f"native-uuid-boundary-{r}" for r in (1,2))
for name in ("xcode.txt","linker.txt"):
    assert (a/name).read_bytes()==(b/name).read_bytes()
rows=[]
sizes=(0,4096,8192,12288,16384,20480,28672,32768,49152,65536)
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
    for size in sizes:
        kind=f"size{size}"
        assert (a/f"{kind}.s").read_bytes()==(b/f"{kind}.s").read_bytes()
        for name in ("main.o","profile.txt","sdk-build.txt"):
            assert (a/lane/kind/name).read_bytes()==(b/lane/kind/name).read_bytes()
        for mode in (("default","no-encryption") if lane=="arm64-ios" else ("default",)):
            data=pair([r/lane/kind/mode/"fixture" for r in (a,b)])
            pos=32
            enc=None
            for _ in range(struct.unpack_from("<I",data,16)[0]):
                cmd,length=struct.unpack_from("<II",data,pos)
                if cmd in (0x21,0x2c):
                    enc=struct.unpack_from("<III",data,pos+8)
                pos+=length
            assert bool(enc)==(lane=="arm64-ios" and mode=="default")
            hits=hypotheses(data)
            row=dict(lane=lane,mode=mode,dataBytes=size,fileBytes=len(data),encryption=enc,matches=hits)
            rows.append(row)
            print(lane,mode,"data",size,"file",len(data),"encryption",enc,"match",bool(hits),"hypotheses",hits)
assert len(rows)==40
for lane in sorted({r["lane"] for r in rows}):
    for mode in sorted({r["mode"] for r in rows if r["lane"]==lane}):
        subset=[r for r in rows if r["lane"]==lane and r["mode"]==mode]
        matches=[r["fileBytes"] for r in subset if r["matches"]]
        misses=[r["fileBytes"] for r in subset if not r["matches"]]
        print("Boundary",lane,mode,"largest match",max(matches,default=None),"smallest miss",min(misses,default=None))
Path("report").mkdir(exist_ok=True)
Path("report/uuid-size-boundary.json").write_text(json.dumps(rows,indent=2)+"\n")
