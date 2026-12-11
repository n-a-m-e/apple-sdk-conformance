"""Mandatory exact-row contracts: coverage, not new native qualification."""
import csv
import hashlib
import json
import sys
from pathlib import Path

def compare(group, baseline, actual, output):
    registry = json.loads((Path(__file__).resolve().parents[1]/"tests/qualification/contracts.json").read_text())
    contract = registry["groups"][group]
    old = baseline.read_text().splitlines()
    new = actual.read_text().splitlines()
    # Exact catalogue is checked in, independently of artifact retention.
    catalogue = json.loads((Path(__file__).resolve().parents[1]/"tests/qualification/required-rows.json").read_text())
    pinned = next(x for x in catalogue if x["group"] == group)
    if pinned["contract"] != contract or set(old) != set(pinned["requiredRows"]):
        raise ValueError(f"{group}: source baseline differs from immutable mandatory catalogue")

    if len(old) != contract["count"] or len(set(old)) != len(old) or not all(old):
        raise ValueError(f"{group}: incomplete/duplicate mandatory baseline: {len(old)} expected {contract['count']}")
    if len(set(new)) != len(new):
        raise ValueError(f"{group}: duplicate actual exact rows")
    present = set(new)
    rows = [{"id":group+"/"+hashlib.sha256(row.encode()).hexdigest(),
             "requiredRow":row,"state":"preserved" if row in present else "missing-or-changed"} for row in old]
    output.mkdir(parents=True, exist_ok=True)
    missing = [row for row in old if row not in present]
    (output/f"{group}.mandatory.json").write_text(json.dumps({"group":group,"contract":contract,"cases":rows,"actualExactRows":len(new),"missing":len(missing),"qualification":"historical-exact-row-preservation-only"},indent=2)+"\n")
    (output/f"{group}.regressions.tsv").write_text("".join(row+"\n" for row in missing))
    print(f"{group}: mandatory={len(old)}, preserved={len(old)-len(missing)}, missing={len(missing)}, actual={len(new)}")
    return len(missing)

if __name__=="__main__":
    group, baseline, actual, out = sys.argv[1:]
    sys.exit(1 if compare(group,Path(baseline),Path(actual),Path(out)) else 0)
