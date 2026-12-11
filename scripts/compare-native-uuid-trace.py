"""Verify native trace outputs and classify observed digest spans."""
import hashlib,json,runpy,itertools
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-uuid-domain-controls.py")))
info=m["info"]
rows=[]
for n in (462,463,464):
    ds=[Path(f"inputs/native-uuid-trace-{r}/symbols{n}") for r in (1,2)]
    orig=[(d/"original").read_bytes() for d in ds]
    assert orig[0]==orig[1]
    for d,b in zip(ds,orig):
        assert hashlib.sha256(b).hexdigest()==(d/"original.sha256").read_text().split()[0]
    uid,off,_,_,sig=info(orig[0])
    raw=orig[0][:off]+bytes(16)+orig[0][off+16:sig]
    for i,d in enumerate(ds,1):
        row={"symbols":n,"replica":i,"bytes":len(raw),"traceAvailable":(d/"trace.json").is_file()}
        if (d/"fixture").is_file():
            b=m["verified"](d/"fixture")
            row["originalEqual"]=b==orig[0]
        if row["traceAvailable"]:
            trace=json.loads((d/"trace.json").read_text())
            row["launchError"]=trace["launchError"]
            events=trace["events"]
            for e in events:
                if "offset" in e and "sha256" in e:
                    pos=e["offset"];end=pos+e["length"]
                    if end<=len(raw): e["finalRangeMatches"]=hashlib.sha256(raw[pos:end]).hexdigest()==e["sha256"]
            # Locate exact native leaf domains even when entry-span capture
            # was unavailable. Hashes are observations, not candidate inputs.
            for e in events:
                if e["kind"] not in ("leaf","direct") or "sha256" not in e: continue
                length=e["length"]
                if 0<length<=len(raw):
                    offsets=[i for i in range(len(raw)-length+1) if hashlib.sha256(raw[i:i+length]).hexdigest()==e["sha256"]]
                    e["matchingFinalOffsets"]=offsets[:64]
                    e["matchingFinalOffsetCount"]=len(offsets)
            updates=[e for e in events if e["kind"]=="update"]
            if updates and all("mergeHex" in e for e in updates):
                digest=bytearray(hashlib.sha256(b"".join(bytes.fromhex(e["mergeHex"]) for e in updates)).digest()[:16])
                digest[6]=(digest[6]&15)|48;digest[8]=(digest[8]&63)|128
                row["observedUpdatesPredictUUID"]=bytes(digest)==uid
            row["events"]=events
        rows.append(row)
        print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/native-trace.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Trace pairs with events",sum(bool(r.get("events")) for r in rows),"of",len(rows))
