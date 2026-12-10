"""Classify original linker comparison reports; diagnostic PASS is not Apple qualification."""
import csv
import sys
from pathlib import Path
import xml.etree.ElementTree as ET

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
    suite = ET.Element("testsuite", name=kind+"-linker-replica-diagnostics")
    counts = dict(tests=0, failures=0, errors=0, skipped=0)
    with (destination/"classified-linkers.tsv").open("w", newline="") as f:
        writer = csv.writer(f, delimiter="\t", lineterminator="\n")
        writer.writerow(["case","observed","classification","native-modern","native-classic","evidence-scope"])
        for key, state, modern, classic, qual in read(kind, path):
            status = classify(state)
            writer.writerow([key,state,status,modern,classic,qual])
            case = ET.SubElement(suite,"testcase",classname=kind+".replica-reproducibility",name=key)
            ET.SubElement(case,"system-out").text = f"{status}; native modern={modern}; native classic={classic}; evidence scope={qual}; no new qualification"
            counts["tests"] += 1
            if status == "FAIL":
                ET.SubElement(case,"failure",message=status)
                counts["failures"] += 1
            elif status == "UNRESOLVED":
                ET.SubElement(case,"error",message=status)
                counts["errors"] += 1
    suite.attrib.update({k:str(v) for k,v in counts.items()})
    ET.ElementTree(suite).write(destination/"linker-tests.xml", encoding="utf-8", xml_declaration=True)

if __name__ == "__main__":
    main()
