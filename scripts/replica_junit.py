"""Shared JUnit serialization for observed replica results, not qualification."""
import xml.etree.ElementTree as ET

class ReplicaJUnit:
    def __init__(self, name):
        self.suite = ET.Element("testsuite", name=name)
        self.counts = dict(tests=0, failures=0, errors=0, skipped=0)

    def add(self, classname, name, status, detail):
        outcomes = {
            "PASS": None, "FAIL": ("failure", "failures"), "XPASS": ("failure", "failures"),
            "UNRESOLVED": ("error", "errors"), "INFRA-FAIL": ("error", "errors"),
            "XFAIL": ("skipped", "skipped"), "UNSUPPORTED": ("skipped", "skipped")
        }
        outcome = outcomes[status]
        case = ET.SubElement(self.suite, "testcase", classname=classname, name=name)
        ET.SubElement(case, "system-out").text = detail
        self.counts["tests"] += 1
        if outcome is not None:
            tag, key = outcome
            ET.SubElement(case, tag, message=status)
            self.counts[key] += 1

    def write(self, path):
        self.suite.attrib.update({k: str(v) for k, v in self.counts.items()})
        ET.ElementTree(self.suite).write(path, encoding="utf-8", xml_declaration=True)
