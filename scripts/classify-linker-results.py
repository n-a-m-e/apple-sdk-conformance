"""Classify original linker comparison reports; diagnostic PASS is not Apple qualification."""
import csv
import sys
from pathlib import Path
from replica_junit import ReplicaJUnit

def classify(state):
    if state == "identical":
        return "PASS"
    if state == "different":
        return "FAIL"
    # No expected-failure promotion without stage-specific, pinned failure evidence.
    return "UNRESOLVED"

def read(kind, path):
    if not path.is_file():
        yield ("missing-report", "missing", "not-comparable", "not-comparable", "incomplete")
        return
    with path.open(newline="") as f:
        reader = csv.DictReader(f, delimiter="\t")
        fields = set(reader.fieldnames or [])
        required = {"target","classification"}
        if kind == "alternative":
            required |= {"tool","sdk","variant","reproducible","vs-native-modern","vs-native-classic","qualification"}
        elif kind == "clean":
            required |= {"candidate","stage","replicas","vs-modern"}
        else:
            raise ValueError(kind)
        if not required <= fields:
            raise ValueError(f"Unexpected report schema: {path}")
        seen = set()
        for row in reader:
            if kind == "alternative":
                key = "/".join(row[k] for k in ("tool","target","sdk","classification","variant"))
                state, modern, classic, qual = (row[k] for k in ("reproducible","vs-native-modern","vs-native-classic","qualification"))
            else:
                key = "/".join(row[k] for k in ("target","candidate","classification","stage"))
                state, modern = row["replicas"], row["vs-modern"]
                classic = row.get("vs-classic", "not-comparable")
                qual = "fresh-comparator-stage:" + row["classification"]
            if key in seen:
                raise ValueError(f"Duplicate result: {key}")
            seen.add(key)
            yield key, state, modern, classic, qual
        if not seen:
            yield ("empty-report", "missing", "not-comparable", "not-comparable", "incomplete")

def main():
    kind, path, destination = sys.argv[1:]
    path, destination = Path(path), Path(destination)
    destination.mkdir(parents=True, exist_ok=True)
    junit = ReplicaJUnit(kind+"-linker-replica-diagnostics")
    with (destination/"classified-linkers.tsv").open("w", newline="") as f:
        writer = csv.writer(f, delimiter="\t", lineterminator="\n")
        writer.writerow(["case","observed","classification","native-modern","native-classic","evidence-scope"])
        for key, state, modern, classic, qual in read(kind, path):
            status = classify(state)
            writer.writerow([key,state,status,modern,classic,qual])
            junit.add(kind+".replica-reproducibility", key, status, f"{status}; native modern={modern}; native classic={classic}; evidence scope={qual}; no new qualification")
    junit.write(destination/"linker-tests.xml")

if __name__ == "__main__":
    main()
