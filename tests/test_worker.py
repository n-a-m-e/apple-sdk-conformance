"""Exercise real orchestration with controlled native command outcomes."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from worker import execute, write_manifest
from verify import verify_manifest


class WorkerTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        cwd = Path.cwd()
        os.chdir(self.root)
        self.addCleanup(os.chdir, cwd)
        self.work = self.root / "scratch"
        for path in ("scratch", "evidence", "payload", "store"):
            Path(path).mkdir()
        env = patch.dict(os.environ, {"RUNNER_TEMP": str(self.root), "CG_STALE": "9", "RC_UUID_SALT": "stale"})
        env.start()
        self.addCleanup(env.stop)
        self.commands = []
        self.fail_stage = None
        self.case = {
            "appDefinition": {"kind": "asm", "leaf": "minimal", "bundle": False},
            "sdk": "public", "target": "device", "triple": "arm64-apple-ios26.2",
            "compiler": "llvm22-clang", "compilerDefinition": {"kind": "nix"},
            "linker": "llvm22-upstream", "linkerDefinition": {"kind": "lld"},
            "profile": {"metadataFlags": [], "deploymentVersion": "26.2", "sdkVersion": "26.2"},
            "runtime": {"CG_SELECTED": "1"},
        }

    def fake_run(self, args, **kwargs):
        self.commands.append((args, dict(kwargs["env"]), kwargs.get("cwd")))
        out, rc = b"", 0
        if args[:2] == ["nix", "build"]:
            name = args[-1].removeprefix(".#").split("^")[0]
            package = self.root / "store" / name
            package.mkdir(exist_ok=True)
            if name.startswith("source-"):
                (package / "source").mkdir(exist_ok=True)
            out = (str(package) + "\n").encode()
        elif args[:3] == ["nix", "hash", "path"]:
            out = b"sha256-test\n"
        elif args[0] == "sha256sum":
            out = b"tool checksum\n"
        elif "-c" in args and args[0].endswith("/clang"):
            Path(args[args.index("-o") + 1]).write_bytes(b"object")
            rc = int(self.fail_stage == "compile")
        elif "-platform_version" in args:
            Path(args[args.index("-o") + 1]).write_bytes(b"executable")
            rc = int(self.fail_stage == "link")
        elif args[0] == "cmake" and "-S" in args:
            reply = self.work / ".cmake/api/v1/reply"
            reply.mkdir(parents=True)
            (reply / "index-test.json").write_text(json.dumps({"reply": {"codemodel-v2": {"jsonFile": "model.json"}}}))
            (reply / "model.json").write_text(json.dumps({"configurations": [
                {"targets": [{"jsonFile": name + ".json"} for name in ("a", "b")]}
            ]}))
            for name in ("a", "b"):
                (reply / (name + ".json")).write_text(json.dumps({
                    "type": "EXECUTABLE", "name": name, "paths": {"source": "suite"},
                    "artifacts": [{"path": "suite/" + name}],
                }))
        elif args[:2] == ["cmake", "--build"]:
            (self.work / "suite").mkdir()
            for name in ("a", "b"):
                (self.work / "suite" / name).write_bytes(name.encode())
            # Only a completed its Ninja edge; b is an incomplete output.
            (self.work / ".ninja_log").write_text("# ninja log v5\n0\t1\t0\tsuite/a\t123\n")
            rc = 1
        elif args[0] in ("cp", "chmod") or args[1:] == ["toolchain", "status"]:
            pass
        elif args[0].endswith("/bin/isim") and args[1] == "build":
            rc = 1
        elif args[-1] == "--version":
            out = b"native tool version\n"
        else:
            self.fail(f"unexpected command {args}")
        stream = kwargs["stdout"]
        if stream == subprocess.PIPE:
            return subprocess.CompletedProcess(args, rc, stdout=out)
        stream.write(out)
        stream.flush()
        return subprocess.CompletedProcess(args, rc)

    def measure(self, case=None):
        with patch("worker.subprocess.run", side_effect=self.fake_run):
            with Path("evidence/worker.log").open("wb") as log:
                return execute(case or self.case, self.work, log)

    def test_native_arguments_and_environment(self):
        self.assertEqual(self.measure(), (None, 0))
        self.assertEqual(Path("evidence/main.o").read_bytes(), b"object")
        self.assertEqual(Path("evidence/executable").read_bytes(), b"executable")
        compile_args, compile_env, _ = next(c for c in self.commands if "-c" in c[0] and c[0][0].endswith("/clang"))
        self.assertEqual(compile_args[1:], ["-target", self.case["triple"], "-isysroot",
                         str(self.root / "store/sdk-public-device"), "-c", "tests/minimal-arm64.s", "-o", "payload/main.o"])
        self.assertEqual(compile_env["CG_SELECTED"], "1")
        self.assertNotIn("CG_STALE", compile_env)
        link_args, link_env, _ = next(c for c in self.commands if "-platform_version" in c[0])
        self.assertIn("-no_adhoc_codesign", link_args)
        self.assertIn("-fixup_chains", link_args)
        self.assertNotIn("RC_UUID_SALT", link_env)

    def test_failed_compile_does_not_publish(self):
        self.fail_stage = "compile"
        self.assertEqual(self.measure(), ("compile", 1))
        self.assertTrue(Path("payload/main.o").is_file())
        self.assertFalse(Path("evidence/main.o").exists())
        self.assertFalse(Path("evidence/executable").exists())

    def test_failed_link_keeps_only_completed_object(self):
        self.fail_stage = "link"
        self.assertEqual(self.measure(), ("link", 1))
        self.assertTrue(Path("evidence/main.o").is_file())
        self.assertTrue(Path("payload/minimal").is_file())
        self.assertFalse(Path("evidence/executable").exists())

    def test_ninja_keeps_only_completed_edges(self):
        case = {k: v for k, v in self.case.items() if k != "appDefinition"}
        case.update(suite="compiler-suite", source={"sourceKey": "suite"}, inspectVersion="22",
                    processor="aarch64", architecture="AArch64", endian="little", flags=[], directories=["suite"])
        self.assertEqual(self.measure(case), ("build", 1))
        configure = next(args for args, _, _ in self.commands if args[0] == "cmake" and "-S" in args)
        self.assertIn("-DHAVE_RE_COMP:BOOL=NO", configure)
        self.assertIn("-DHAVE_LIB_RT:BOOL=NO", configure)
        self.assertEqual(Path("evidence/executables/suite/a").read_bytes(), b"a")
        self.assertFalse(Path("evidence/executables/suite/b").exists())
        self.assertEqual(len(json.loads(Path("evidence/artifacts.json").read_text())), 2)

    def test_rejected_swift_project_keeps_native_tool_identities(self):
        case = dict(self.case, sdk="isim", target="simulator-x86_64", appDefinition={
            "kind": "xcode-project", "sourceKey": "isim", "directory": "fixture",
            "leaf": "Demo", "container": "Demo.xcodeproj", "scheme": "Demo",
            "configuration": "Release", "swift": True,
        })
        ld = self.root / "store/llvm22-upstream/bin/ld64.lld"
        with patch("worker.shutil.which", return_value=str(ld)):
            self.assertEqual(self.measure(case), ("build", 1))
        for name in ("isim.nar", "sdk.nar", "swift.nar", "tools.sha256"):
            self.assertTrue((Path("evidence") / name).is_file())
        self.assertFalse(Path("evidence/executable").exists())
        hashes = next(args for args, _, _ in self.commands if args[0] == "sha256sum")
        self.assertIn(str(self.root / "store/isim-distribution/bin/isim"), hashes)
        self.assertIn(str(self.root / "store/isim-swift/bin/swift-frontend"), hashes)
        self.assertTrue(any(args[1:] == ["toolchain", "status"] for args, _, _ in self.commands))

    def test_native_manifest_agrees_with_independent_reader(self):
        root = Path("evidence")
        (root / "nested").mkdir()
        (root / "nested/SHA256SUMS").write_text("nested")
        (root / "file").write_text("original")
        write_manifest(root)
        self.assertEqual(set(verify_manifest(root)), {"file", "nested/SHA256SUMS"})
        write_manifest(root)
        self.assertEqual(set(verify_manifest(root)), {"file", "nested/SHA256SUMS"})
        (root / "file").write_text("changed")
        with self.assertRaises(ValueError):
            verify_manifest(root)


if __name__ == "__main__":
    unittest.main()
