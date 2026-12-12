"""Test the actual narrow SDK transformation, without a compiler or SDK."""
from pathlib import Path
import tempfile
import unittest

from retarget_sdk_stubs import retarget, retarget_tree


class RetargetTests(unittest.TestCase):
    def test_multiline_targets_and_no_other_changes(self):
        original = (
            "--- !tapi-tbd\n"
            "targets: [ x86_64-macos,\n"
            "           arm64-macos, arm64e-macos ]\n"
            "install-name: /usr/lib/arm64-macos.dylib\n"
            "current-version: 1351\n"
            "exports:\n"
            "  - targets: [ arm64-macos ]\n"
            "    symbols: [ _arm64-macos, _x86_64-macos ]\n"
            "# targets: [ arm64-macos ]\n"
        )
        expected = original.replace(
            "targets: [ x86_64-macos,\n           arm64-macos",
            "targets: [ x86_64-ios-simulator,\n           arm64-ios",
        ).replace("  - targets: [ arm64-macos ]", "  - targets: [ arm64-ios ]")
        self.assertEqual(retarget(original), expected)
        self.assertEqual(retarget(expected), expected)

    def test_colliding_targets(self):
        self.assertEqual(
            retarget("targets: [ arm64-macos, arm64-ios, x86_64-macos ]\n"),
            "targets: [ arm64-ios, x86_64-ios-simulator ]\n",
        )

    def test_legacy_platform_and_unrelated_fields(self):
        original = "platform: macosx # origin\narchs: [ x86_64 ]\nsymbols: [ _macos ]\n"
        self.assertEqual(retarget(original), original.replace("platform: macosx", "platform: ios"))
        unchanged = "targets: [ arm64-ios, x86_64-ios-simulator ]\r\n"
        self.assertEqual(retarget(unchanged), unchanged)

    def test_no_symlink_following(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "sdk"
            root.mkdir()
            outside = root.parent / "outside.tbd"
            content = "targets: [ arm64-macos ]\n"
            outside.write_text(content)
            (root / "alias.tbd").symlink_to(outside)
            (root / "real.tbd").write_text(content)
            retarget_tree(root)
            self.assertEqual(outside.read_text(), content)
            self.assertTrue((root / "alias.tbd").is_symlink())
            self.assertEqual((root / "real.tbd").read_text(), "targets: [ arm64-ios ]\n")
