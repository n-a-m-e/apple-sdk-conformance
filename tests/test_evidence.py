"""Independent fixture tests for the real evidence reader."""
import json
from pathlib import Path
import tempfile
import unittest

from evidence import digest, safe_read, verify_manifest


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

    def test_invalid_exit(self):
        (self.root / "worker.exit").write_text("-1")
        self.manifest()
        self.invalid()


if __name__ == "__main__":
    unittest.main()
