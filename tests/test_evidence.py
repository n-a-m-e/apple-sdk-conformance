"""Independent fixture tests for the real evidence reader."""
import json
from pathlib import Path
import tempfile
import unittest

from evidence import digest, safe_read, verify_manifest, product_matches, completed_products, source_identity, complete_partitions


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
        (self.root / "worker.log").write_text("native output\n")
        (self.root / "host.txt").write_text("fixture host\n")
        (self.root / "object").write_bytes(b"test object")
        self.manifest()

    def manifest(self):
        files = sorted((p for p in self.root.rglob("*") if p.is_file() and p.name != "SHA256SUMS"),
                       key=lambda p: p.relative_to(self.root).as_posix())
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

    def test_manifest_order_is_canonical(self):
        manifest = self.root / "SHA256SUMS"
        manifest.write_text("\n".join(reversed(manifest.read_text().splitlines())) + "\n")
        self.invalid()

    def test_nested_inventory(self):
        (self.root / "a").mkdir()
        (self.root / "a" / "object").write_bytes(b"nested")
        (self.root / "a.txt").write_bytes(b"flat")
        self.manifest()
        self.assertIn("a/object", verify_manifest(self.root))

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

    def test_pinned_source_identity(self):
        pin = "sha256-" + "A" * 43 + "="
        definition = {"sourceKey": "upstream"}
        lock = {"root": "root", "nodes": {"root": {"inputs": {"upstream": "source"}},
                                          "source": {"locked": {"narHash": pin}}}}
        (self.root / "source.nar").write_text(pin + "\n")
        self.manifest()
        self.assertEqual(source_identity(self.root, verify_manifest(self.root), definition, lock), pin)
        (self.root / "source.nar").write_text("sha256-" + "B" * 43 + "=\n")
        self.manifest()
        with self.assertRaises(ValueError):
            source_identity(self.root, verify_manifest(self.root), definition, lock)

    def test_partial_outputs_follow_completed_stages(self):
        for stage in ("setup", "sdk", "compiler", "source", "compile", "unknown"):
            self.assertEqual(completed_products(stage), ())
        self.assertEqual(completed_products("linker"), ("main.o",))
        self.assertEqual(completed_products("link"), ("main.o",))
        self.assertEqual(completed_products("collect"), ("main.o",))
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

if __name__ == "__main__":
    unittest.main()
