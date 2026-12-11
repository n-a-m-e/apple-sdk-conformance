"""Read-only comparison of debug UUID traces and their original byte domains."""
import hashlib,json,runpy,struct,os
from pathlib import Path
m=runpy.run_path("scripts/handmade-mold-uuid.py")
info=m["info"]
rows=[]
for size in (0,49152):
    for mode in (("debug","debug-alternate","debug-signed") if os.environ.get("UUID_MULTI_DEBUG_TRACE")=="1" else ("debug","debug-alternate")):
        for replica in (1,2):
            d=Path(f"inputs/debug-uuid-trace-{replica}/size{size}/{mode}")
            b=(d/"original").read_bytes()
            assert hashlib.sha256(b).hexdigest()==(d/"original.sha256").read_text().split()[0]
            uid,off,_,_,sig=info(b)
            raw=b[:off]+bytes(16)+b[off+16:sig]+bytes(len(b)-sig)
            row={"size":size,"mode":mode,"replica":replica,"bytes":len(b),"traceAvailable":(d/"trace.json").is_file()}
            if (d/"fixture").is_file():
                fixture=(d/"fixture").read_bytes()
                assert hashlib.sha256(fixture).hexdigest()==(d/"SHA256SUMS").read_text().split()[0]
                row["originalEqual"]=fixture==b
                row["originalUuidEqual"]=info(fixture)[0]==uid
                # Analyze the actual traced bytes if the debug-map paths differ.
                actual,off,_,_,sig=info(fixture)
                raw=fixture[:off]+bytes(16)+fixture[off+16:sig]+bytes(len(fixture)-sig)
                uid=actual
            if row["traceAvailable"]:
                trace=json.loads((d/"trace.json").read_text())
                events=trace["events"]
                for e in events:
                    if "offset" in e and "sha256" in e:
                        p=e["offset"];z=p+e["length"]
                        e["finalRangeMatches"]=z<=len(raw) and hashlib.sha256(raw[p:z]).hexdigest()==e["sha256"]
                updates=[e for e in events if e["kind"]=="update"]
                if updates and all("mergeHex" in e for e in updates):
                    h=bytearray(hashlib.sha256(b"".join(bytes.fromhex(e["mergeHex"]) for e in updates)).digest()[:16])
                    h[6]=(h[6]&15)|48;h[8]=(h[8]&63)|128
                    row["updatesPredictUuid"]=bytes(h)==uid
                row["events"]=events
            rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/debug-uuid-traces.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Trace observations",sum(bool(r.get("events")) for r in rows),"of",len(rows))
