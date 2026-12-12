"""Translate the upstream harness status files to JUnit, not a second test runner."""
import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

out = Path(sys.argv[1])
expected = int(sys.argv[2])
statuses = sorted((out / "results").glob("*/*.status"))
suite = ET.Element("testsuite", name="mold-macho")
rows = []
for path in statuses:
    state = path.read_text().strip()
    if state not in {"pass", "skip", "fail"}:
        raise ValueError(f"invalid upstream status: {path}")
    target, name = path.parent.name, path.stem
    if not path.with_suffix(".log").is_file():
        raise ValueError(f"missing upstream log: {path}")
    case = ET.SubElement(suite, "testcase", classname=target, name=name)
    if state == "skip":
        ET.SubElement(case, "skipped")
    elif state == "fail":
        ET.SubElement(case, "failure", message="upstream test failed")
    rows.append({"target": target, "test": name, "status": state})
complete = len(rows) == expected and expected > 0
failures = sum(row["status"] == "fail" for row in rows)
skipped = sum(row["status"] == "skip" for row in rows)
suite.set("tests", str(len(rows)))
suite.set("failures", str(failures))
suite.set("skipped", str(skipped))
ET.ElementTree(suite).write(out / "junit.xml", encoding="utf-8", xml_declaration=True)
(out / "outcomes.json").write_text(json.dumps({"expected": expected, "complete": complete, "tests": rows}, indent=2) + "\n")
if not complete or failures or skipped == len(rows) or int((out / "harness.exit").read_text()) != 0:
    raise SystemExit("upstream runtime suite incomplete, failed or entirely skipped")
