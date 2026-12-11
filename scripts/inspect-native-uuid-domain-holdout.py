"""Compare original native encryption and file-size holdout fixtures."""
import runpy, struct, json
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
pair,hypotheses,info=(m[k] for k in ("pair","hypotheses","info"))
root=Path("inputs")
a,b=(root/f"native-uuid-domain-{r}" for r in (1,2))
for name in ("fixture.s","filled.s","xcode.txt","linker.txt"):
    assert (a/name).read_bytes()==(b/name).read_bytes(),name
rows=[]
for lane in m["lanes"]:
    for kind in ("plain","filled"):
        for name in ("main.o","profile.txt","sdk-build.txt"):
            assert (a/lane/kind/name).read_bytes()==(b/lane/kind/name).read_bytes()
        modes=["default","pad10000"]
        if lane=="arm64-ios":
            modes+=["no-encryption","pad10000-no-encryption"]
        for mode in modes:
            data=pair([r/lane/kind/mode/"fixture" for r in (a,b)])
            pos=32
            enc=None
            for _ in range(struct.unpack_from("<I",data,16)[0]):
                cmd,size=struct.unpack_from("<II",data,pos)
                if cmd in (0x21,0x2c):
                    enc=struct.unpack_from("<III",data,pos+8)
                pos+=size
            if lane=="arm64-ios" and "no-encryption" in mode:
                assert enc is None, "native linker did not remove encryption metadata"
            elif lane=="arm64-ios":
                assert enc is not None
            row=dict(lane=lane,fixture=kind,mode=mode,size=len(data),encryption=enc,matches=hypotheses(data))
            rows.append(row)
            print(lane,kind,mode,"size",len(data),"encryption",enc,"matches",row["matches"])
assert len(rows)==24
Path("report").mkdir(exist_ok=True)
Path("report/uuid-domain-holdout.json").write_text(json.dumps(rows,indent=2)+"\n")
