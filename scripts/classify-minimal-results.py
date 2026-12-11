"""Classify already-verified minimal replica reports; never grant Apple qualification."""
import csv
import json
from pathlib import Path
from replica_junit import ReplicaJUnit

def classify(state, held, logs):
    if state == "identical":
        return "XPASS" if held else "PASS"
    if state == "compile-only":
        return "UNSUPPORTED"
    if state == "different":
        return "FAIL"
    if state == "inputs-differ":
        return "UNRESOLVED"
    if held and len(logs) == held["replicaCount"] and all(all(signature in log for signature in held["logContains"]) for log in logs):
        return "XFAIL"
    if any("429 Too Many Requests" in log or "HTTP 429" in log for log in logs):
        return "INFRA-FAIL"
    return "UNRESOLVED"

def main():
    root = Path("report")
    holds = json.loads(Path("retry-holds.json").read_text())
    cases = list(csv.DictReader((root/"replicas.tsv").open(), delimiter="\t"))
    junit = ReplicaJUnit("minimal-independent-replica-reproducibility")
    with (root/"classified-replicas.tsv").open("w") as f:
        writer = csv.writer(f, delimiter="\t", lineterminator="\n")
        writer.writerow(["app","target","sdk","observed","classification","contract"])
        for row in cases:
            app, target, sdk, state = (row[k] for k in ("app","target","sdk","status"))
            lane = sdk+"--"+target
            held = next((h["expected"] for h in holds if h["active"] and h["family"]=="minimal" and h["lane"]==lane and h["expected"]["application"]==app), None)
            logs = []
            for replica in (1,2):
                d = Path("evidence")/f"linux-minimal-{lane}-{replica}"
                p = d/app/"build.log"
                logs.append(p.read_text(errors="replace") if p.is_file() else "")
            status = classify(state,held,logs)
            writer.writerow([app,target,sdk,state,status,"replica-reproducibility-only"])
            junit.add(f"{app}.{target}", sdk, status, f"{status}; observed={state}; not Apple qualification")
    junit.write(root/"replica-tests.xml")

if __name__ == "__main__":
    main()
