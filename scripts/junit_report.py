"""Machine-readable observations; the conformance gate remains separate."""
import json
import xml.etree.ElementTree as ET


def write_junit(path, observed, regressions, rules, violations):
    suite = ET.Element("testsuite", name="fresh-conformance")

    def case(group, name, status, detail=None):
        node = ET.SubElement(suite, "testcase", classname=group, name=name)
        if status == "skip":
            ET.SubElement(node, "skipped", message=detail or "expected failure")
        elif status == "fail":
            ET.SubElement(node, "failure", message=detail or "not qualified")
        elif status == "error":
            ET.SubElement(node, "error", message=detail or "missing or invalid evidence")
        return node

    for identifier, row in sorted(observed.items()):
        expected = row["expectedFailure"]
        for replica, outcome in enumerate(row["replicas"], 1):
            status = outcome["status"]
            code = ("pass" if status == "complete" else "error" if status in {"missing", "invalid"}
                    else "skip" if expected else "fail")
            case(identifier, f"build-replica-{replica}", code, json.dumps(outcome, sort_keys=True))
        code = "pass" if row["independentEqual"] else "skip" if expected else "fail"
        case(identifier, "independent-reproduction", code, row["state"])
        # Apple comparison is an observation, not a required success for research candidates.
        if not row["case"]["reference"]:
            node = ET.SubElement(suite, "testcase", classname=identifier, name="apple-comparison")
            ET.SubElement(node, "system-out").text = json.dumps({
                key: row.get(key) for key in ("referenceComparable", "payloadEqual", "officialEquality")
            })
            if not row["referenceComparable"]:
                ET.SubElement(node, "skipped", message="no comparable reproduced payloads")
    for row in regressions:
        identifier = row["case"]["id"]
        for replica, outcome in enumerate(row["replicas"], 1):
            for test in row["case"]["tests"]:
                actual = outcome.get("tests", {}).get(test)
                rule = rules.get((identifier, test))
                code = ("error" if actual is None else "skip" if rule and actual == rule["expected"]
                        else "pass" if actual == "PASS" and not rule else "fail")
                case(identifier, f"{test}-replica-{replica}", code, actual or outcome["status"])
        case(identifier, "independent-regression-reproduction",
             "pass" if row["reproduced"] else "fail", "different or incomplete replica evidence")
    for index, violation in enumerate(violations, 1):
        case("expectations", str(index), "fail", json.dumps(violation, sort_keys=True))
    cases = suite.findall("testcase")
    for key, element in (("failures", "failure"), ("errors", "error"), ("skipped", "skipped")):
        suite.set(key, str(sum(node.find(element) is not None for node in cases)))
    suite.set("tests", str(len(cases)))
    ET.ElementTree(suite).write(path, encoding="utf-8", xml_declaration=True)
