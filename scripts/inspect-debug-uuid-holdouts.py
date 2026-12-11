"""Read-only holdout for multiple native debug objects and nonzero timestamps."""
import hashlib,json,runpy
from pathlib import Path
m=runpy.run_path("scripts/verify-debug-uuid-rule.py")
u=runpy.run_path("scripts/handmade-mold-uuid.py")
rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
    for size in (0,49152):
        for kind in ("executable","dylib","bundle"):
            group={}
            for mode in ("debug","debug-alternate","debug-signed","debug-stripped"):
                ps=[Path(f"inputs/native-uuid-debug-holdout-{r}/{lane}/size{size}/{kind}/{mode}") for r in (1,2)]
                row={"lane":lane,"size":size,"kind":kind,"mode":mode,"exits":[int((p/"link.exit").read_text()) for p in ps]}
                if row["exits"]==[0,0]:
                    blobs=[]
                    for p in ps:
                        b=(p/"fixture").read_bytes()
                        assert hashlib.sha256(b).hexdigest()==(p/"SHA256SUMS").read_text().split()[0]
                        blobs.append(b)
                    row["replicasEqual"]=blobs[0]==blobs[1]
                    row["uuidReplicasEqual"]=u["info"](blobs[0])[0]==u["info"](blobs[1])[0]
                    group[mode]=blobs[0]
                    if mode=="debug-stripped":
                        leaf=b"libuuid-fixture.dylib" if kind=="dylib" else b"fixture"
                        row["uuidMatches"]=all(u["recovered_uuid"](b,leaf)==u["info"](b)[0] for b in blobs)
                    else:
                        try:
                            preds=[m["predict"](b,b"fixture",allow_signed=mode=="debug-signed") for b in blobs]
                            row.update(preds[0]);row["uuidMatchesBoth"]=all(p["uuidMatches"] for p in preds)
                        except (AssertionError,ValueError,IndexError) as e:
                            row["predictionError"]=str(e) or type(e).__name__
                    if mode=="debug-alternate" and "debug" in group:
                        row["alternateSameUuid"]=u["info"](group["debug"])[0]==u["info"](blobs[0])[0]
                rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==72
Path("report").mkdir(exist_ok=True)
Path("report/debug-holdouts.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Holdout matches",sum(bool(r.get("uuidMatchesBoth",r.get("uuidMatches"))) for r in rows),"of",len(rows))

assert all(r.get("replicasEqual") and r.get("uuidMatchesBoth",r.get("uuidMatches")) for r in rows), "Complex debug holdout recovery failed"
