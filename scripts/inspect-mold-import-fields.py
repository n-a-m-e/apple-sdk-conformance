"""Read-only field analysis of intact native Rust Mold imported-call relinks."""
import json,runpy
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
p=runpy.run_path(str(Path(__file__).with_name("inspect-import-holdout.py")))
rows=[]
for source in ("asm","c"):
    for variant in ("executable","executable-no-uuid"):
        outputs={}
        for mode,pattern in (("native","native/imported/{r}/x86_64"),("mold","inputs/non-llvm-mold-legacylayout-{r}/imported/x86_64")):
            dirs=[Path(pattern.format(r=r))/source/variant for r in (1,2)]
            pair=[m["verified"](d/"imported",d/"SHA256SUMS") for d in dirs]
            assert pair[0]==pair[1],(mode,source,variant)
            outputs[mode]=pair[0]
        a,b=outputs.values()
        diff=m["compare"](a,b)
        row=dict(source=source,variant=variant,sizes=diff["sizes"],differences=diff["overlapDifferences"],
            sections=diff["sectionsChanged"],symbols={k:p["symbols"](v) for k,v in outputs.items()},
            dyldTables={k:p["imports"](v) for k,v in outputs.items()},
            tableOrder={k:p["table_order"](v) for k,v in outputs.items()},
            regions=p["classify"](a,b,diff))
        rows.append(row)
        print(json.dumps({k:v for k,v in row.items() if k!="regions"}),flush=True)
        print("Mold field counts",source,variant,json.dumps(row["regions"]["counts"]),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/mold-import-fields.json").write_text(json.dumps(rows,indent=2)+"\n")
