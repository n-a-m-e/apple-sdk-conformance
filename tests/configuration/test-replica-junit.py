import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, "scripts")
from replica_junit import ReplicaJUnit

junit = ReplicaJUnit("synthetic")
for status in ("PASS", "FAIL", "XPASS", "UNRESOLVED", "INFRA-FAIL", "XFAIL", "UNSUPPORTED"):
    junit.add("synthetic", status, status, "synthetic, not qualification")
with tempfile.TemporaryDirectory() as directory:
    p = Path(directory)/"test.xml"
    junit.write(p)
    root = ET.parse(p).getroot()
    assert root.attrib == {"name":"synthetic", "tests":"7", "failures":"2", "errors":"2", "skipped":"2"}
    assert [c.get("name") for c in root.findall("testcase")] == ["PASS", "FAIL", "XPASS", "UNRESOLVED", "INFRA-FAIL", "XFAIL", "UNSUPPORTED"]
    assert len(root.findall(".//failure")) == len(root.findall(".//error")) == len(root.findall(".//skipped")) == 2
