"""Verify the recovered SDK transformations on small text fixtures."""
from pathlib import Path
import runpy
import tempfile
import unittest

prepare = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/prepare-tbd.py"))["prepare"]


class SDKPreparationTests(unittest.TestCase):
    def test_retarget_and_align_preserve_other_content(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            stub = root / "libSystem.B.tbd"
            original = ("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-macos, x86_64-macos ]\n"
                        "install-name: /usr/lib/libSystem.B.dylib\ncurrent-version: 2.0.0\n"
                        "compatibility-version: 1.0.0\nexports: [ _write ]\n"
                        "--- !tapi-tbd\ntbd-version: 4\nplatform: macosx\n"
                        "install-name: /usr/lib/child.dylib\ncurrent-version: 9.0.0\nexports: [ _child ]\n")
            stub.write_text(original)
            (root / "libSystem.tbd").symlink_to(stub.name)
            (root / "untouched.h").write_text("arm64-macos")
            prepare(root)
            retargeted = original.replace("arm64-macos", "arm64-ios").replace(
                "x86_64-macos", "x86_64-ios-simulator").replace("platform: macosx", "platform: ios")
            self.assertEqual(stub.read_text(), retargeted)
            prepare(root, ("1356.0.0", "1.0.0"))
            expected = retargeted.replace("current-version: 2.0.0\ncompatibility-version: 1.0.0",
                                          "compatibility-version: 1.0.0\ncurrent-version: 1356.0.0")
            self.assertEqual(stub.read_text(), expected)
            self.assertTrue((root / "libSystem.tbd").is_symlink())
            self.assertEqual((root / "untouched.h").read_text(), "arm64-macos")
            prepare(root, ("1356.0.0", "1.0.0"))
            self.assertEqual(stub.read_text(), expected)

    def test_missing_umbrella_is_not_silently_repaired(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "libSystem.tbd").write_text("--- !tapi-tbd\ntbd-version: 4\ninstall-name: /usr/lib/child.dylib\n")
            with self.assertRaises(ValueError):
                prepare(root, ("1356.0.0", "1.0.0"))
