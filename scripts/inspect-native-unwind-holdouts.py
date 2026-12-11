"""Native holdout decode, compare original bytes before inspecting unwind structure."""
import hashlib,json,runpy,struct
from pathlib import Path
m=runpy.run_path("scripts/inspect-handmade-unwind-tables.py")
rows=[]
for lane in ("arm64-ios","x86_64-ios-simulator"):
    for mode in ("single","multiple","mixed"):
        bases=[Path(f"inputs/native-unwind-holdout-{r}/{lane}/{mode}") for r in (1,2)]
        for p in bases:
            for line in (p/"inputs.sha256").read_text().splitlines():
                digest,name=line.split()
                assert hashlib.sha256((p/name).read_bytes()).hexdigest()==digest
        assert (bases[0]/"main.o").read_bytes()==(bases[1]/"main.o").read_bytes()
        a,b=[m["checked"](p/"fixture") for p in bases]
        assert a==b
        _,sections,_=m["m"]["describe"](a)
        text=sections["__TEXT/__text"]
        row={"lane":lane,"mode":mode,"text":text,"unwind":m["describe"](a)}
        rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==6
Path("report").mkdir(exist_ok=True)
Path("report/unwind-holdouts.json").write_text(json.dumps(rows,indent=2)+"\n")
