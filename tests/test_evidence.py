"""Independent fixture tests for the real evidence reader."""
import json
from pathlib import Path
import tempfile
import unittest

from evidence import digest, safe_read, verify_manifest, product_matches, all_matches, completed_products, source_identity, equality_groups, outcome_matches, complete_partitions, reference_reproduced


class EvidenceTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve() / "result"
        self.root.mkdir()
        self.identity = {"commit": "abc", "run": "1", "attempt": "2", "plan": "hash"}
        self.case = {"id": "fixture"}
        (self.root / "identity.json").write_text(json.dumps(self.identity))
        (self.root / "case.json").write_text(json.dumps(self.case | {"replica": 1}))
        (self.root / "worker.exit").write_text("0\n")
        (self.root / "host.txt").write_text("fixture host\n")
        (self.root / "object").write_bytes(b"test object")
        self.manifest()

    def manifest(self):
        files = sorted(p for p in self.root.rglob("*") if p.is_file() and p.name != "SHA256SUMS")
        (self.root / "SHA256SUMS").write_text("".join(f"{digest(p)}  ./{p.relative_to(self.root)}\n" for p in files))

    def read(self):
        return safe_read(self.root, self.case, 1, self.identity)

    def invalid(self):
        data, outcome = self.read()
        self.assertIsNone(data)
        self.assertEqual(outcome["status"], "invalid")

    def test_shared_manifest(self):
        self.assertIn("object", verify_manifest(self.root))

    def test_valid(self):
        data, outcome = self.read()
        self.assertEqual(outcome["status"], "measured")
        self.assertEqual(data["exit"], 0)

    def test_missing_result(self):
        self.root = self.root / "missing"
        self.assertEqual(self.read()[1]["status"], "missing")

    def test_tampered_object(self):
        (self.root / "object").write_bytes(b"tampered")
        self.invalid()

    def test_unlisted_file(self):
        (self.root / "unexpected").write_text("extra")
        self.invalid()

    def test_missing_file(self):
        (self.root / "object").unlink()
        self.invalid()

    def test_missing_manifest(self):
        (self.root / "SHA256SUMS").unlink()
        self.invalid()

    def test_wrong_attempt_even_with_valid_hashes(self):
        (self.root / "identity.json").write_text(json.dumps(self.identity | {"attempt": "1"}))
        self.manifest()
        self.invalid()

    def test_wrong_replica_even_with_valid_hashes(self):
        (self.root / "case.json").write_text(json.dumps(self.case | {"replica": 2}))
        self.manifest()
        self.invalid()

    def test_duplicate_manifest_record(self):
        p = self.root / "SHA256SUMS"
        p.write_text(p.read_text() + p.read_text().splitlines()[0] + "\n")
        self.invalid()

    def test_manifest_path_traversal(self):
        p = self.root / "SHA256SUMS"
        p.write_text(p.read_text() + "0" * 64 + "  ../outside\n")
        self.invalid()

    def test_symlink(self):
        (self.root / "symlink").symlink_to("object")
        self.manifest()
        self.invalid()

    def test_missing_host_evidence(self):
        (self.root / "host.txt").unlink()
        self.manifest()
        self.invalid()

    def test_empty_host_evidence(self):
        (self.root / "host.txt").write_text("")
        self.manifest()
        self.invalid()

    def test_invalid_exit(self):
        (self.root / "worker.exit").write_text("-1")
        self.manifest()
        self.invalid()


    def test_independent_product_equality(self):
        other = self.root.parent / "other"
        other.mkdir()
        for root, object_bytes in ((self.root, b"first"), (other, b"second")):
            (root / "object").write_bytes(object_bytes)
            (root / "executable").write_bytes(b"identical executable")
        def artifact(root):
            return {"root": root, "manifest": {p: digest(root / p) for p in ("object", "executable")}}
        a, b = artifact(self.root), artifact(other)
        self.assertEqual(product_matches(a, b, ("object", "executable")),
                         {"object": False, "executable": True})
        self.assertEqual(product_matches(a, None, ("object", "executable")),
                         {"object": None, "executable": None})
        # A claimed matching digest is not sufficient: cmp still checks bytes.
        b["manifest"]["object"] = a["manifest"]["object"]
        self.assertIs(product_matches(a, b, ("object",))["object"], False)

    def test_replica_outcomes_preserve_unknowns(self):
        passed = {"status": "complete", "exit": 0}
        failed = {"status": "build-failed", "exit": 1, "stage": "compile"}
        self.assertEqual(outcome_matches(passed, failed),
                         {"statusEqual": False, "exitEqual": False, "stageEqual": None})
        self.assertEqual(outcome_matches(failed, failed),
                         {"statusEqual": True, "exitEqual": True, "stageEqual": True})
        self.assertEqual(outcome_matches(passed, {"status": "missing"}),
                         {"statusEqual": None, "exitEqual": None, "stageEqual": None})
        first = passed | {"tests": {"a": "PASS", "b": "FAIL"}}
        second = passed | {"tests": {"a": "FAIL", "c": "PASS"}}
        self.assertEqual(outcome_matches(first, second)["testsEqual"],
                         {"a": False, "b": None, "c": None})
        self.assertIs(outcome_matches(first, second)["inventoryEqual"], False)
        self.assertIs(outcome_matches(first, second)["selectedTestsEqual"], False)

    def test_discovered_and_selected_inventories_are_independent(self):
        first = {"status": "complete", "exit": 0, "inventory": ["a", "b"],
                 "tests": {"a": "PASS"}}
        second = first | {"inventory": ["b", "a"], "tests": {"b": "PASS"}}
        result = outcome_matches(first, second)
        self.assertIs(result["inventoryEqual"], True)
        self.assertIs(result["selectedTestsEqual"], False)
        different = first | {"inventory": ["a", "c"]}
        self.assertIs(outcome_matches(first, different)["inventoryEqual"], False)
        self.assertIs(outcome_matches(first, different)["selectedTestsEqual"], True)
        missing = {"status": "missing"}
        self.assertIsNone(outcome_matches(first, missing)["inventoryEqual"])
        self.assertIsNone(outcome_matches(first, missing)["selectedTestsEqual"])
        self.assertIs(outcome_matches(first, first)["selectedTestsEqual"], True)

    def test_cross_implementation_groups(self):
        other = self.root.parent / "other"
        other.mkdir()
        (other / "object").write_bytes((self.root / "object").read_bytes())
        h = digest(self.root / "object")
        a = {"root": self.root, "manifest": {"object": h}}
        b = {"root": other, "manifest": {"object": h}}
        self.assertEqual(equality_groups([
            ("a", a, "object"), ("b", b, "object"), ("missing", None, "object"),
        ]), [{"sha256": h, "members": ["a", "b"]}])
        (other / "object").write_bytes(b"different")
        with self.assertRaises(ValueError):
            equality_groups([("a", a, "object"), ("b", b, "object")])

    def test_pinned_source_identity(self):
        pin = "sha256-" + "A" * 43 + "="
        definition = {"source": "github:owner/project/revision", "sourceNarHash": pin}
        record = {"uri": definition["source"], "hash": pin}
        (self.root / "source.json").write_text(json.dumps(record))
        self.manifest()
        self.assertEqual(source_identity(self.root, verify_manifest(self.root), definition), pin)
        record["hash"] = "sha256-" + "B" * 43 + "="
        (self.root / "source.json").write_text(json.dumps(record))
        self.manifest()
        with self.assertRaises(ValueError):
            source_identity(self.root, verify_manifest(self.root), definition)

    def test_alternate_source_record(self):
        definition = {"source": "github:owner/project/revision"}
        record = {"uri": definition["source"], "hash": "sha256-" + "A" * 43 + "="}
        (self.root / "lit-source.json").write_text(json.dumps(record))
        self.manifest()
        self.assertEqual(source_identity(self.root, verify_manifest(self.root), definition, "lit-source.json"), record["hash"])
        record["hash"] = "sha256-invalid"
        (self.root / "lit-source.json").write_text(json.dumps(record))
        self.manifest()
        with self.assertRaises(ValueError):
            source_identity(self.root, verify_manifest(self.root), definition, "lit-source.json")

    def test_partial_outputs_follow_completed_stages(self):
        for stage in ("setup", "sdk", "compiler", "source", "compile", "unknown"):
            self.assertEqual(completed_products(stage), ())
        self.assertEqual(completed_products("linker"), ("main.o",))
        self.assertEqual(completed_products("link"), ("main.o",))
        self.assertEqual(completed_products("prepare-bundle"), ("main.o",))
        self.assertEqual(completed_products("package"), ("main.o", "executable"))

    def test_native_partition_coverage(self):
        a = {"status": "complete", "inventory": ["a", "b"], "tests": {"a": "FAIL"}}
        b = a | {"tests": {"b": "PASS"}}
        self.assertTrue(complete_partitions([a, b]))
        self.assertFalse(complete_partitions([a]))
        self.assertFalse(complete_partitions([a, a, b]))
        self.assertFalse(complete_partitions([a, b | {"inventory": ["b"]}]))
        self.assertFalse(complete_partitions([a, b | {"status": "missing"}]))

    def test_reference_reproduction_requires_measured_bytes(self):
        passed = {"status": "complete", "exit": 0}
        missing = {"status": "missing"}
        failed = {"status": "build-failed", "exit": 1}
        self.assertIs(reference_reproduced([passed, passed], {"exe": True}), True)
        self.assertIs(reference_reproduced([passed, missing], {"exe": None}), None)
        self.assertIs(reference_reproduced([failed, failed], {}), None)
        self.assertIs(reference_reproduced([passed, passed], {"exe": None}), None)
        self.assertIs(reference_reproduced([passed, failed], {"object": False}), False)

    def test_comparison_summary_preserves_unknowns(self):
        self.assertIs(all_matches([True, True]), True)
        self.assertIs(all_matches([True, False, None]), False)
        self.assertIsNone(all_matches([True, None]))
        self.assertIsNone(all_matches([]))


if __name__ == "__main__":
    unittest.main()
