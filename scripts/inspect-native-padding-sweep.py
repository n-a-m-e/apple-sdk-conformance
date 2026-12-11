"""Holdout tests of the empirical reservation model on original paired native fixtures."""
import json, runpy
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-native-text-layout.py")))
layout, checked, predict = (m[k] for k in ("text_layout","checked","predicted_first"))
root=Path("inputs")
a,b=(root/f"native-padding-sweep-{r}" for r in (1,2))
for name in ("fixture.s","aligned.s","xcode.txt","linker.txt"):
    assert (a/name).read_bytes()==(b/name).read_bytes(),name
rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator","arm64-macos","x86_64-macos"):
    arch,platform=lane.split("-",1)
    for kind in ("plain","aligned"):
        for name in ("main.o","profile.txt","sdk-build.txt"):
            assert (a/lane/kind/name).read_bytes()==(b/lane/kind/name).read_bytes(),(lane,kind,name)
        for mode in ("default","pad0","pad10","pad40","pad80","no-uuid"):
            blobs=[checked(r/lane/kind/mode/"fixture",r/lane/kind/mode/"SHA256SUMS") for r in (a,b)]
            assert blobs[0]==blobs[1],(lane,kind,mode)
            row=layout(blobs[0])
            minimum=32 if mode in ("default","no-uuid") else int(mode[3:],16)
            predicted=predict(row,arch,platform,minimum)
            refined=predict(row,arch,platform,minimum,floor=True)
            actual=row["firstSection"]["offset"]
            row.update(lane=lane,fixture=kind,mode=mode,prediction=predicted,actual=actual,exact=actual==predicted,refinedPrediction=refined,refinedExact=actual==refined)
            rows.append(row)
            print(lane,kind,mode,"header",row["headerBytes"],"actual",actual,"predicted",predicted,"exact",row["exact"],"refined",refined,"refined exact",row["refinedExact"])
assert len(rows)==60
print("Exact predictions:",sum(r["exact"] for r in rows),"of",len(rows))
print("Refined predictions:",sum(r["refinedExact"] for r in rows),"of",len(rows))
Path("report").mkdir(exist_ok=True)
Path("report/padding-holdout.json").write_text(json.dumps(rows,indent=2)+"\n")
