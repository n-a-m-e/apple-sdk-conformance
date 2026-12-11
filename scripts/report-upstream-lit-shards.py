"""Require the complete native lit partition and preserve original classifications."""
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
out=Path(sys.argv[1])
expected=set(json.loads(Path("ci/upstream-macho-tests.json").read_text())["tests"])
observed={}
for shard in (1,2):
    for case in ET.parse(out/f"shard-{shard}.xml").iter("testcase"):
        name=case.attrib["name"].rsplit("/",1)[-1]
        if name in observed: raise ValueError("Duplicate test "+name)
        status="FAIL" if case.find("failure") is not None else "ERROR" if case.find("error") is not None else "SKIPPED" if case.find("skipped") is not None else "PASS"
        observed[name]={"shard":shard,"result":status}
assert set(observed)==expected, (set(observed),expected)
print(json.dumps({"coverageComplete":True,"qualification":False,"cases":observed},indent=2))
