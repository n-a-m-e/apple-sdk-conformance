"""Offline report archive contract tests, with no GitHub calls."""
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tarfile
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("reports","scripts/verify-report-archive.py")
reports = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reports)


class TestReportArchive(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.files = {
            "sources.json": json.dumps([dict(id="fixture",run="7",commit="a"*40,
                artifact="fixture-report",file="report.tsv",header="target\tstatus")]).encode(),
            "artifact-identities.json": json.dumps([dict(run="7",name="fixture-report",
                id=10,digest="sha256:"+"b"*64,size_in_bytes=20)]).encode(),
            "reports/fixture/report.tsv": b"target\tstatus\nsimulator\tmissing\n",
        }
        self.files["SHA256SUMS"] = "".join(
            hashlib.sha256(data).hexdigest()+"  ./"+name+"\n"
            for name,data in sorted(self.files.items())).encode()

    def make_archive(self):
        path = self.root/"report.tar"
        with tarfile.open(path,"w") as t:
            for name,data in self.files.items():
                entry = tarfile.TarInfo("./"+name)
                entry.size = len(data)
                t.addfile(entry,io.BytesIO(data))
        return path

    def test_original_report_bytes(self):
        dest = self.root/"verified"
        reports.verify(self.make_archive(),dest)
        for name,data in self.files.items():
            self.assertEqual((dest/name).read_bytes(),data)

    def test_reject_modified_report(self):
        self.files["reports/fixture/report.tsv"] += b"tampered\n"
        with self.assertRaises(ValueError):
            reports.verify(self.make_archive(),self.root/"bad")
        self.assertFalse((self.root/"bad").exists())

    def test_reject_unexpected_file(self):
        self.files["reports/fixture/payload.tar"] = b"unexpected"
        with self.assertRaises(ValueError):
            reports.verify(self.make_archive(),self.root/"bad")

    def test_reject_missing_checksum(self):
        self.files["SHA256SUMS"] = b""
        with self.assertRaises(ValueError):
            reports.verify(self.make_archive(),self.root/"bad")


if __name__=="__main__":
    unittest.main()
