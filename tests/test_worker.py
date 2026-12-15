"""Exercise real orchestration with controlled native command outcomes."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from worker import check_run, execute, relink_artifact_pattern, shared_input, write_manifest
from verify import digest, verify_manifest, planned_cases
from test_evidence import cmake_reply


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
        Path("xcode-policy.json").write_text(json.dumps({
            "xcodePath": str(self.root / "store"), "xcodeVersion": "26.3",
            "xcodeBuild": "17C529", "iosSDKVersion": "26.2", "sdkBuilds": {"iphoneos": "23C57"},
        }))
        env = patch.dict(os.environ, {"RUNNER_TEMP": str(self.root), "RC_UUID_SALT": "stale",
                                     "RC_DEBUG_OPTIONS": "1", "RC_DEBUG_PREFIX_MAP": "/old=/other",
                                     "LIT_OPTS": "--ignore-fail", "LIT_FILTER": "not-selected",
                                     "LIT_XFAIL": "*", "LIT_NUM_SHARDS": "2", "FILECHECK_OPTS": "--allow-empty",
                                     "CLANG": "/undeclared/clang",
                                     "ISIM_PACKAGE_CACHE": "/stale/packages", "ISIM_SWIFT_TOOLCHAIN": "/stale/swift",
                                     "CLANG_MODULE_CACHE_PATH": "/stale/modules",
                                     "CPATH": "/undeclared/include", "CPLUS_INCLUDE_PATH": "/undeclared/cxx",
                                     "LIBRARY_PATH": "/undeclared/lib", "SDKROOT": "/undeclared/sdk",
                                     "CCC_OVERRIDE_OPTIONS": "+-g", "CLANG_NO_DEFAULT_CONFIG": "1",
                                     "NASMENV": "-DUNDECLARED=1", "CFLAGS": "-g", "LDFLAGS": "-L/undeclared/lib",
                                     "CMAKE_TOOLCHAIN_FILE": "/undeclared/toolchain.cmake",
                                     "CMAKE_PREFIX_PATH": "/undeclared/prefix", "TAR_OPTIONS": "--gzip",
                                     "CMAKE_BUILD_TYPE": "Debug", "CMAKE_CONFIGURATION_TYPES": "Debug",
                                     "CMAKE_APPLE_SILICON_PROCESSOR": "x86_64",
                                     "CMAKE_POLICY_VERSION_MINIMUM": "4.0",
                                     "CMAKE_INSTALL_MODE": "ABS_SYMLINK",
                                     "CMAKE_INCLUDE_PATH": "/undeclared/include",
                                     "CMAKE_LIBRARY_PATH": "/undeclared/lib",
                                     "CMAKE_FRAMEWORK_PATH": "/undeclared/frameworks",
                                     "CMAKE_PROGRAM_PATH": "/undeclared/bin",
                                     "CMAKE_APPBUNDLE_PATH": "/undeclared/apps",
                                     "CMAKE_INSTALL_PREFIX": "/undeclared/install",
                                     "CMAKE_CROSSCOMPILING_EMULATOR": "/undeclared/emulator",
                                     "CMAKE_C_IMPLICIT_LINK_DIRECTORIES_EXCLUDE": "/selected/lib",
                                     "CMAKE_CXX_IMPLICIT_LINK_LIBRARIES_EXCLUDE": "System",
                                     "CMAKE_ASM_IMPLICIT_LINK_DIRECTORIES_EXCLUDE": "/selected/asm/lib",
                                     "CMAKE_C_COMPILER_LAUNCHER": "ccache",
                                     "CMAKE_CXX_LINKER_LAUNCHER": "/undeclared/linker-launcher",
                                     "CMAKE_ASM_COMPILER_LAUNCHER": "/undeclared/assembler-launcher",
                                     "MAKEFLAGS": "-n", "MFLAGS": "-n", "GNUMAKEFLAGS": "-i",
                                     "MAKEOVERRIDES": "CC=unselected", "MAKEFILES": "/undeclared/Makefile",
                                     "XCODE_XCCONFIG_FILE": "/undeclared/settings.xcconfig",
                                     "TOOLCHAINS": "undeclared.toolchain", "DEVELOPER_DIR": "/undeclared/xcode"})
        env.start()
        self.addCleanup(env.stop)
        Path("tests").mkdir()
        Path("tests/minimal-arm64.s").touch()
        self.commands = []
        self.fail_stage = None
        self.sdk_build = "23C57"
        self.case = {
            "products": ["main.o", "executable"],
            "appDefinition": {"kind": "direct", "leaf": "minimal",
                              "file": "tests/minimal-arm64.s", "flags": []},
            "source": {},
            "sdk": "public", "host": "linux", "target": "device", "triple": "arm64-apple-ios26.2",
            "compiler": "llvm22-clang", "compilerDefinition": {
                "executable": "clang", "driverProbeArgs": ["-###"],
                "compileSteps": [["{compiler}", "-target", "{triple}", "-isysroot", "{sdk}",
                                  "{flags}", "{metadataFlags}", "-c", "{source}", "-o", "{object}"]],
            },
            "linker": "llvm22-upstream", "linkerDefinition": {
                "executable": "ld64.lld", "clangLinkInterface": "darwin", "linkFlags": ["-fixup_chains"],
                "linkCommand": ["{linker}", "-arch", "{arch}", "-platform_version", "{platform}",
                                "{deployment}", "{sdkVersion}", "-no_adhoc_codesign", "{linkFlags}",
                                "-syslibroot", "{sdk}", "{object}", "-lSystem", "{libraries}", "-o", "{output}"],
            },
            "profile": {"metadataFlags": [], "sdkVersion": "26.2"},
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
        elif args == ["/usr/bin/xcodebuild", "-version"]:
            out = b"Xcode 26.3\nBuild version 17C529\n"
        elif args[0] == "/usr/bin/xcrun":
            out = ({"--show-sdk-version": "26.2", "--show-sdk-build-version": self.sdk_build,
                    "--show-sdk-path": str(self.root / "store")}.get(args[-1], "/native/bin/" + args[-1]) + "\n").encode()
        elif args[:3] == ["nix", "hash", "path"]:
            out = b"sha256-test\n"
        elif args[:2] == ["nix", "path-info"]:
            out = json.dumps({p: {"narHash": "sha256-" + "A" * 43 + "=", "narSize": 100}
                              for p in args[3:]}).encode()
        elif "-###" in args:
            out = b"native expanded driver arguments\n"
        elif args[0].endswith("/ld") and args[1:] in (["-ld_new", "-v"], ["-ld_classic", "-v"]):
            out = (f"Apple ld selected {args[1]}\n").encode()
        elif args[1:] == ["version"] and args[0].endswith("/zig"):
            out = b"0.17.0\n"
        elif args[0].endswith("/llvm-config"):
            out = b"22.1.0\nAArch64 X86\nOFF\nRelease\nx86_64-linux\nON\nshared\n"
        elif args[0].endswith("/ld64.lld") and args[1:] == ["--version"]:
            out = b"LLD 22.1.0\n"
        elif args[0].endswith("/clang") and args[1:] == ["--version"]:
            version = "18.1.8" if "llvm18-clang" in Path(args[0]).parts else "22.1.0"
            out = f"clang version {version}\n".encode()
        elif args[0].endswith("/clang") and args[1:] == ["-print-resource-dir"]:
            package = Path(args[0]).resolve().parent.parent
            version = "18" if package.name == "llvm18-clang" else "22"
            out = (str(package / "lib/clang" / version) + "\n").encode()
        elif args[:2] == ["nix", "develop"]:
            build = self.work / "build"
            project = next(arg.split("=", 1)[1] for arg in args if arg.startswith("-DLLVM_ENABLE_PROJECTS="))
            site = (build / "tools" / project if project else build) / "test"
            site.mkdir(parents=True)
            (build / "CMakeCache.txt").write_text("native cache\n")
            (site / "lit.site.cfg.py").write_text(
                f'config.llvm_tools_dir = lit_config.substitute(path(r"{build / "bin"}"))\n'
                'lit_config.load_config(config, "/upstream/lit.cfg.py")\n')
        elif args[:2] == ["ln", "-sf"]:
            for source in map(Path, args[2:-1]):
                dest = Path(args[-1])
                if dest.is_dir():
                    dest = dest / source.name
                dest.unlink(missing_ok=True)
                dest.symlink_to(source)
        elif args[0] == "python3" and args[1].endswith("/lit.py"):
            if "--show-tests" in args:
                out = b"-- Available Tests --\n  lld :: MachO/a.s\n"
            else:
                Path("evidence/lit.json").write_text('{"tests": [{"name": "lld :: MachO/a.s", "code": "PASS"}]}')
        elif args[1:] == ["--version"]:
            out = b"native tool version\n"
        elif args[0] == "sha256sum":
            out = b"tool checksum\n"
        elif "-c" in args and args[0].endswith("/clang"):
            Path(args[args.index("-o") + 1]).write_bytes(b"object")
            rc = int(self.fail_stage == "compile")
        elif args[0].endswith("/zig") and args[1] == "build-exe":
            output = next(arg.split("=", 1)[1] for arg in args if arg.startswith("-femit-bin="))
            Path(output).write_bytes(b"executable")
            rc = int(self.fail_stage == "link")
        elif "-platform_version" in args or "-Wl,-ld_new" in args or "-Wl,-ld_classic" in args:
            exe = Path(args[args.index("-o") + 1])
            exe.write_bytes(b"executable")
            exe.chmod(0o644)
            rc = int(self.fail_stage == "link")
        elif args[0] == "cmake" and "-S" in args:
            self.assertTrue((self.work / ".cmake/api/v1/query/codemodel-v2").is_file())
            (self.work / "CMakeCache.txt").write_text("native application cache\n")
            (self.work / "CMakeFiles").mkdir()
            (self.work / "CMakeFiles/CMakeConfigureLog.yaml").write_text("---\nevents: []\n")
            rc = int(self.fail_stage == "configure")
            if not rc:
                cmake_reply(self.work / ".cmake/api/v1/reply")
        elif args[:2] == ["ninja", "-j"]:
            self.assertEqual(args, ["ninja", "-j", "2", "-v", "-k", "0", "suite/a", "suite/b"])
            self.assertEqual(kwargs["cwd"], self.work)
            (self.work / "suite").mkdir()
            for name in ("a", "b"):
                (self.work / "suite" / name).write_bytes(name.encode())
            # Only a completed its Ninja edge; b is an incomplete output.
            (self.work / ".ninja_log").write_text("# ninja log v5\n0\t1\t0\tsuite/a\t123\n")
            rc = 1
        elif args[:3] == ["install", "-m", "644"]:
            Path(args[-1]).write_bytes(Path(args[-2]).read_bytes())
            Path(args[-1]).chmod(0o644)
        elif args[0] == "tar":
            Path(args[args.index("-cf") + 1]).write_bytes(b"mock archive")
        elif args[0] in ("cp", "chmod"):
            pass
        elif args[:3] == ["timeout", "360", "perl"]:
            out = b"native Makefile report\n"
        elif args[0] == "/usr/bin/xcodebuild" and args[-1] == "build":
            rc = 1
        elif args[0].endswith("/bin/isim") and args[1] == "build":
            rc = 1
        else:
            self.fail(f"unexpected command {args}")
        stream = kwargs["stdout"]
        if stream == subprocess.PIPE:
            return subprocess.CompletedProcess(args, rc, stdout=out)
        stream.write(out)
        stream.flush()
        return subprocess.CompletedProcess(args, rc)

    def measure(self, case=None, dependencies=None, resolved_dependencies=None):
        if dependencies is None:
            dependencies = {
                "sdk-public-device", "sdk-public-alternate-label", "sdk-isim-simulator",
                "llvm22-clang", "llvm22-upstream", "zig17-native", "source-fixture", "source-suite",
                "source-isim", "isim-distribution", "swift-624", "source-lit22",
                "lit-llvm-22", "llvm-site-shell-22",
            }
        with patch("worker.subprocess.run", side_effect=self.fake_run):
            with Path("evidence/worker.log").open("wb") as log:
                return execute(case or self.case, self.work, log, dependencies,
                               {} if resolved_dependencies is None else resolved_dependencies)

    def test_current_run_identity_rejects_changed_plan_and_attempt(self):
        plan = Path("plan.json")
        plan.write_text("{}")
        identity = {"commit": "abc", "run": "1", "attempt": "2", "plan": digest(plan)}
        Path("run.json").write_text(json.dumps(identity))
        with patch.dict(os.environ, {"GITHUB_SHA": "abc", "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "2"}), \
                patch("verify.subprocess.run") as git, \
                patch("verify.subprocess.check_output", return_value="abc\n"):
            self.assertEqual(check_run(), identity)
            git.assert_called_with(["git", "diff", "--quiet", "HEAD", "--"], check=True)
            with patch.dict(os.environ, {"GITHUB_RUN_ATTEMPT": "3"}):
                with self.assertRaisesRegex(ValueError, "wrong run attempt or plan"):
                    check_run()
            plan.write_text('{"changed": true}')
            with self.assertRaisesRegex(ValueError, "wrong run attempt or plan"):
                check_run()

    def test_unplanned_dependency_is_not_built(self):
        self.assertEqual(self.measure(dependencies=set()), ("setup", 1))
        self.assertFalse(any(args[:2] == ["nix", "build"] for args, _, _ in self.commands))
        self.assertIn("unplanned Linux dependency: sdk-public-device",
                      Path("evidence/worker.log").read_text())

    def test_worker_reuses_only_rooted_dependency_paths_between_fresh_cases(self):
        resolved = {}
        self.assertEqual(self.measure(resolved_dependencies=resolved), (None, 0))
        self.assertEqual(len(resolved), 3)
        Path("evidence").rename("first-evidence")
        Path("payload").rename("first-payload")
        Path("evidence").mkdir()
        Path("payload").mkdir()
        self.work = self.root / "second-scratch"
        self.work.mkdir()
        self.commands.clear()
        self.assertEqual(self.measure(resolved_dependencies=resolved), (None, 0))
        self.assertFalse(any(args[:2] == ["nix", "build"] for args, _, _ in self.commands))
        self.assertEqual(sum(args[:3] == ["nix", "hash", "path"] for args, _, _ in self.commands), 1)
        self.assertEqual(sum(args[0] == "sha256sum" for args, _, _ in self.commands), 2)
        self.assertTrue(any("-c" in args and "-###" not in args for args, _, _ in self.commands))
        self.assertEqual(Path("evidence/main.o").read_bytes(), Path("first-evidence/main.o").read_bytes())
        self.assertEqual(Path("evidence/executable").read_bytes(), Path("first-evidence/executable").read_bytes())
        self.assertEqual(self.measure(dependencies=set(), resolved_dependencies=resolved), ("setup", 1))
        self.assertIn("unplanned Linux dependency", Path("evidence/worker.log").read_text())

    def test_native_arguments_and_environment(self):
        self.assertEqual(self.measure(), (None, 0))
        self.assertEqual(Path("evidence/main.o").read_bytes(), b"object")
        self.assertEqual(Path("evidence/executable").read_bytes(), b"executable")
        self.assertTrue(Path("evidence/tools.sha256").is_file())
        self.assertTrue(Path("evidence/linker.sha256").is_file())
        hashes = [args for args, _, _ in self.commands if args[0] == "sha256sum"]
        self.assertEqual(hashes, [
            ["sha256sum", str(self.root / "store/llvm22-clang/bin/clang")],
            ["sha256sum", str(self.root / "store/llvm22-upstream/bin/ld64.lld")],
        ])
        compile_args, compile_env, _ = next(c for c in self.commands if "-c" in c[0] and "-###" not in c[0] and c[0][0].endswith("/clang"))
        self.assertEqual(compile_args[1:], ["-target", self.case["triple"], "-isysroot",
                         str(self.root / "store/sdk-public-device"), "-c", "tests/minimal-arm64.s", "-o", "payload/main.o"])
        self.assertFalse({"RC_UUID_SALT", "RC_DEBUG_OPTIONS", "RC_DEBUG_PREFIX_MAP"} & compile_env.keys())
        self.assertFalse(any(k.startswith("LIT_") or k == "FILECHECK_OPTS" for k in compile_env))
        for _, env, _ in self.commands:
            self.assertFalse({"RC_DEBUG_OPTIONS", "RC_DEBUG_PREFIX_MAP",
                              "CPATH", "CPLUS_INCLUDE_PATH", "LIBRARY_PATH", "SDKROOT",
                              "CCC_OVERRIDE_OPTIONS", "CLANG_NO_DEFAULT_CONFIG", "NASMENV",
                              "CFLAGS", "LDFLAGS", "CMAKE_TOOLCHAIN_FILE",
                              "CMAKE_PREFIX_PATH", "CMAKE_BUILD_TYPE", "CMAKE_CONFIGURATION_TYPES",
                              "CMAKE_APPLE_SILICON_PROCESSOR",
                              "CMAKE_INCLUDE_PATH", "CMAKE_LIBRARY_PATH", "CMAKE_FRAMEWORK_PATH",
                              "CMAKE_PROGRAM_PATH", "CMAKE_APPBUNDLE_PATH", "CMAKE_INSTALL_PREFIX",
                              "CMAKE_CROSSCOMPILING_EMULATOR", "CMAKE_C_IMPLICIT_LINK_DIRECTORIES_EXCLUDE",
                              "CMAKE_CXX_IMPLICIT_LINK_LIBRARIES_EXCLUDE", "CMAKE_ASM_IMPLICIT_LINK_DIRECTORIES_EXCLUDE",
                              "CMAKE_C_COMPILER_LAUNCHER", "CMAKE_CXX_LINKER_LAUNCHER",
                              "CMAKE_ASM_COMPILER_LAUNCHER",
                              "MAKEFLAGS", "MFLAGS", "GNUMAKEFLAGS", "MAKEOVERRIDES", "MAKEFILES",
                              "XCODE_XCCONFIG_FILE", "TOOLCHAINS",
                              "DEVELOPER_DIR"} & env.keys())
        self.assertEqual(compile_env["ZIG_GLOBAL_CACHE_DIR"], str(self.work / "global"))
        self.assertEqual(compile_env["ZIG_LOCAL_CACHE_DIR"], str(self.work / "local"))
        self.assertEqual(compile_env["CLANG_MODULE_CACHE_PATH"], str(self.work / "clang-module-cache"))
        link_args, link_env, _ = next(c for c in self.commands if "-platform_version" in c[0])
        self.assertIn("-no_adhoc_codesign", link_args)
        self.assertIn("-fixup_chains", link_args)
        self.assertNotIn("RC_UUID_SALT", link_env)

    def test_native_versions_and_driver_expansion(self):
        self.assertEqual(self.measure(), (None, 0))
        self.assertIn("clang version", Path("evidence/compiler-version.txt").read_text())
        self.assertIn("LLD", Path("evidence/linker-version.txt").read_text())
        self.assertIn("native expanded driver arguments", Path("evidence/compile-driver-0.txt").read_text())
        compile = next(args for args, _, _ in self.commands if "-c" in args and "-###" not in args)
        self.assertIn(compile + ["-###"], [args for args, _, _ in self.commands])
        self.assertFalse(Path("evidence/link-driver.txt").exists())

    def test_driver_probe_is_declared_not_inferred_from_executable_name(self):
        definition = dict(self.case["compilerDefinition"])
        del definition["driverProbeArgs"]
        self.assertEqual(self.measure(dict(self.case, compilerDefinition=definition)), (None, 0))
        self.assertFalse(Path("evidence/compile-driver-0.txt").exists())
        self.assertFalse(any("-###" in args for args, _, _ in self.commands))

    def test_apple_classic_link_driver_and_version_probe_select_same_linker(self):
        case = dict(self.case, host="macos", sdk="apple", compiler="apple-clang", linker="apple-classic",
                    linkerDefinition={"executable": "ld", "versionArgs": ["-ld_classic", "-v"], "linkFlags": ["-Wl,-ld_classic"],
                        "linkCommand": ["{compiler}", "-target", "{triple}", "-isysroot", "{sdk}",
                                        "{linkFlags}", "-Wl,-no_adhoc_codesign", "{object}",
                                        "{libraries}", "-o", "{output}"]})
        self.assertEqual(self.measure(case), (None, 0))
        self.assertIn("Apple ld selected -ld_classic", Path("evidence/linker-version.txt").read_text())
        self.assertIn(["/native/bin/ld", "-ld_classic", "-v"], [args for args, _, _ in self.commands])
        self.assertIn("native expanded driver arguments", Path("evidence/link-driver.txt").read_text())
        link = next(args for args, _, _ in self.commands if "-Wl,-ld_classic" in args and "-###" not in args)
        self.assertIn(link + ["-###"], [args for args, _, _ in self.commands])

    def test_failed_diagnostic_is_not_a_failed_build(self):
        fake = self.fake_run
        def fail_probe(args, **kwargs):
            if "-###" in args or args[1:] == ["--version"]:
                raise subprocess.TimeoutExpired(args, 30)
            return fake(args, **kwargs)
        with patch.object(self, "fake_run", side_effect=fail_probe):
            self.assertEqual(self.measure(), (None, 0))
        self.assertIn("diagnostic compile-driver-0.txt:", Path("evidence/worker.log").read_text())

    def test_source_paths_cannot_escape_local_or_pinned_root(self):
        with tempfile.TemporaryDirectory() as outside:
            external = Path(outside) / "source.s"
            external.touch()
            Path("tests/escape.s").symlink_to(external)
            src = self.root / "store/source-fixture/source"
            src.mkdir(parents=True)
            (src / "escape.s").symlink_to(self.root / "tests/minimal-arm64.s")
            for definition, file in (({}, "tests/escape.s"),
                                     ({"sourceKey": "fixture"}, "escape.s")):
                with self.subTest(source=definition):
                    self.commands.clear()
                    case = dict(self.case, source=definition,
                                appDefinition=dict(self.case["appDefinition"], file=file))
                    self.assertEqual(self.measure(case), ("infrastructure", 1))
                    self.assertIn("missing or unsafe source", Path("evidence/worker.log").read_text())
                    self.assertFalse(any("-c" in args and args[0].endswith("/clang")
                                         for args, _, _ in self.commands))

    def test_bundle_collection_preserves_original_linker_mode(self):
        src = self.root / "store/source-fixture/source"
        src.mkdir(parents=True)
        (src / "main.s").touch()
        (src / "Info.plist").write_bytes(b"original plist")
        case = dict(self.case, source={"sourceKey": "fixture"},
                    products=["main.o", "executable", "payload.tar"],
                    appDefinition=dict(self.case["appDefinition"], file="main.s", plist="Info.plist"))
        self.assertEqual(self.measure(case), (None, 0))
        exe = Path("payload/minimal.app/minimal")
        self.assertEqual(exe.stat().st_mode & 0o777, 0o644)
        self.assertEqual((exe.parent / "Info.plist").read_bytes(), b"original plist")
        self.assertTrue(Path("evidence/payload.tar").is_file())
        args, env, _ = next(c for c in self.commands if c[0][0] == "tar")
        self.assertNotIn("TAR_OPTIONS", env)
        self.assertEqual(args[1:7], ["--format=gnu", "--sort=name", "--mtime=@0",
                                     "--owner=0", "--group=0", "--numeric-owner"])

    def test_target_triple_drives_platform_and_deployment(self):
        case = dict(self.case, target="alternate-label", triple="arm64-apple-ios17.4-simulator")
        self.assertEqual(self.measure(case), (None, 0))
        args = next(args for args, _, _ in self.commands if "-platform_version" in args)
        i = args.index("-platform_version")
        self.assertEqual(args[i + 1:i + 4], ["ios-simulator", "17.4", "26.2"])
        self.assertEqual(args[args.index("-arch") + 1], "arm64")

    def test_compiler_target_variables_do_not_override_link_target(self):
        case = dict(self.case, compilerDefinition=dict(self.case["compilerDefinition"],
                    targetVariables={"arm64": {"triple": "compiler-only-target"}}))
        self.assertEqual(self.measure(case), (None, 0))
        compile_args = next(args for args, _, _ in self.commands if "-c" in args and "-###" not in args)
        self.assertEqual(compile_args[compile_args.index("-target") + 1], "compiler-only-target")
        link_args = next(args for args, _, _ in self.commands if "-platform_version" in args)
        self.assertEqual(link_args[link_args.index("-arch") + 1], "arm64")
        self.assertEqual(link_args[link_args.index("-syslibroot") + 1],
                         str(self.root / "store/sdk-public-device"))

    def test_native_zig_linker_uses_selected_target_triple(self):
        definition = {
            "executable": "zig", "versionArgs": ["version"], "linkFlags": [],
            "linkCommand": ["{linker}", "build-exe", "-fno-lld", "-target",
                            "{processor}-ios.{deployment}{abiSuffix}", "--sysroot", "{sdk}",
                            "-L", "{sdk}/usr/lib", "{object}", "-lSystem",
                            "-fno-adhoc-codesign", "{libraries}", "-femit-bin={output}"],
        }
        for triple, expected in (
            ("arm64-apple-ios17.4", "aarch64-ios.17.4"),
            ("x86_64-apple-ios17.4-simulator", "x86_64-ios.17.4-simulator"),
            ("arm64-apple-ios17.4-simulator", "aarch64-ios.17.4-simulator"),
        ):
            with self.subTest(triple=triple):
                self.commands.clear()
                case = dict(self.case, target="alternate-label", triple=triple,
                            linker="zig17-native", linkerDefinition=definition)
                self.assertEqual(self.measure(case), (None, 0))
                args = next(args for args, _, _ in self.commands if args[0].endswith("/zig") and args[1] == "build-exe")
                self.assertEqual(args[args.index("-target") + 1], expected)
                self.assertIn("-fno-lld", args)

    def test_declared_source_flags_and_libraries(self):
        src = self.root / "store/source-fixture/source"
        src.mkdir(parents=True)
        (src / "main.m").touch()
        case = dict(self.case, source={"sourceKey": "fixture"},
                    appDefinition={"kind": "direct", "file": "main.m", "flags": ["-fobjc-arc"],
                                   "linkFlags": ["-framework", "Foundation", "-lobjc"],
                                   "leaf": "fixture"},
                    profile=dict(self.case["profile"], metadataFlags=["-Xclang", "-target-sdk-version=26.2"]))
        self.assertEqual(self.measure(case), (None, 0))
        compile_args = next(args for args, _, _ in self.commands if "-c" in args and "-###" not in args and args[0].endswith("/clang"))
        self.assertEqual(compile_args[compile_args.index("-isysroot") + 2:],
                         ["-fobjc-arc", "-Xclang", "-target-sdk-version=26.2", "-c",
                          str(src / "main.m"), "-o", "payload/main.o"])
        link_args = next(args for args, _, _ in self.commands if "-platform_version" in args)
        self.assertEqual(link_args[link_args.index("-lSystem") + 1:],
                         ["-framework", "Foundation", "-lobjc", "-o", "payload/fixture"])

    def test_shared_tool_inventory_covers_all_pipeline_stages(self):
        case = dict(self.case, compilerDefinition=dict(self.case["compilerDefinition"],
            compileSteps=self.case["compilerDefinition"]["compileSteps"] * 2))
        self.assertEqual(self.measure(case), (None, 0))
        hashes = [args for args, _, _ in self.commands if args[0] == "sha256sum"]
        self.assertEqual(hashes[0], ["sha256sum", str(self.root / "store/llvm22-clang/bin/clang")])
        self.assertEqual(len(hashes), 2)
        self.assertEqual(sum("-c" in args and "-###" not in args for args, _, _ in self.commands), 2)

    def test_relink_artifact_pattern_selects_only_current_origin_shards(self):
        destination = {"id": "ubuntu-24.04-0", "caseIds": ["d"]}
        # Real runner labels contain a dot; the other shard names exercise
        # cross-host sources, duplicate origins and irrelevant requests.
        plan = {"shards": [destination, {"id": "macos-26-1", "caseIds": ["a", "b"]},
                           {"id": "ubuntu-24.04-2", "caseIds": ["c"]},
                           {"id": "macos-26-3", "caseIds": ["other"]}],
                "relinks": [{"origin": origin, "destination": "d"} for origin in ("a", "b", "c")]
                + [{"origin": "other", "destination": "a"}]}
        plan["cases"] = [{"id": cid} for s in plan["shards"] for cid in s["caseIds"]]
        _, shards = planned_cases(plan)
        self.assertEqual(relink_artifact_pattern(plan, shards, destination, 2, {"attempt": "7"}),
                         "shard-7-{macos-26-1,ubuntu-24.04-2}-2")
        plan["relinks"] = plan["relinks"][:2]
        self.assertEqual(relink_artifact_pattern(plan, shards, destination, 1, {"attempt": "8"}),
                         "shard-8-macos-26-1-1")
        plan["relinks"] = []
        with self.assertRaisesRegex(ValueError, "empty or invalid"):
            relink_artifact_pattern(plan, shards, destination, 1, {"attempt": "8"})

    def test_shared_shard_index_rejects_duplicate_shard_ids(self):
        plan = {"cases": [{"id": "a"}, {"id": "b"}],
                "shards": [{"id": "same", "caseIds": ["a"]},
                           {"id": "same", "caseIds": ["b"]}]}
        with self.assertRaisesRegex(ValueError, "duplicate planned shards"):
            planned_cases(plan)

    def test_shared_input_verifies_current_attempt_replica_and_manifest(self):
        origin = dict(self.case, id="origin", app="fixture", ref="apple-reference")
        dest = dict(origin, id="destination")
        cases = {"origin": origin, "destination": dest}
        shards = {"origin": "source-shard", "destination": "destination-shard"}
        request = {"origin": "origin", "destination": "destination"}
        identity = {"commit": "abc", "run": "1", "attempt": "2", "plan": "hash"}
        root = Path("results/shard-2-source-shard-1/result-origin-1")
        root.mkdir(parents=True)
        Path("flake.lock").write_text("{}")
        record = {"identity": identity, "case": "origin", "replica": 1, "exit": 1, "stage": "link"}
        (root / "measurement.json").write_text(json.dumps(record))
        for name in ("worker.log", "main.o"):
            (root / name).write_text("original evidence")
        (root / "host.txt").write_text("Linux 6.14.0 x86_64\n")
        for name in ("tools.sha256", "linker.sha256"):
            (root / name).write_text("a" * 64 + "  /native/bin/tool\n")
        (root / "sdk.nar").write_text("sha256-" + "A" * 43 + "=\n")
        write_manifest(root)
        with patch("verify.inspect_unsigned"):
            path, metadata = shared_input(shards, cases, request, 1, identity)
            self.assertEqual(path, root / "main.o")
            self.assertEqual(metadata, {"origin": "origin", "replica": 1, "sha256": digest(path)})
            # Even a manifest-covered object cannot bypass the common setup gate.
            (root / "measurement.json").write_text(json.dumps(record | {"stage": "setup"}))
            write_manifest(root)
            with self.assertRaisesRegex(ValueError, "origin has no verified object"):
                shared_input(shards, cases, request, 1, identity)
            (root / "measurement.json").write_text(json.dumps(record))
            write_manifest(root)
            with self.assertRaisesRegex(ValueError, "missing current-attempt"):
                shared_input(shards, cases, request, 2, identity)
            with self.assertRaisesRegex(ValueError, "missing current-attempt"):
                shared_input(shards, cases, request, 1, identity | {"attempt": "3"})
            path.write_text("tampered")
            with self.assertRaisesRegex(ValueError, "manifest or checksum mismatch"):
                shared_input(shards, cases, request, 1, identity)
            (root / "measurement.json").write_text(json.dumps(record | {"replica": 2}))
            write_manifest(root)
            with self.assertRaisesRegex(ValueError, "wrong measurement identity"):
                shared_input(shards, cases, request, 1, identity)

    def test_shared_object_is_linked_without_compilation(self):
        original = self.root / "original.o"
        original.write_bytes(b"independent origin object")
        native_run = subprocess.run

        def native(args, **kwargs):
            if args[0] == "cmp":
                return native_run(args, **kwargs)
            return self.fake_run(args, **kwargs)

        with patch("worker.subprocess.run", side_effect=native) as run:
            with Path("evidence/worker.log").open("wb") as log:
                self.assertEqual(execute(self.case, self.work, log,
                    {"sdk-public-device", "llvm22-clang", "llvm22-upstream"}, {}, shared_object=original), (None, 0))
        self.assertIn(["cmp", "-s", str(self.root / "evidence/main.o"), str(original)],
                      [call.args[0] for call in run.call_args_list])
        self.assertEqual(Path("evidence/main.o").read_bytes(), original.read_bytes())
        self.assertFalse(any("-c" in args or "-###" in args for args, _, _ in self.commands))
        self.assertTrue(Path("evidence/executable").is_file())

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
        from ninja_evidence import completed_paths
        case = {k: v for k, v in self.case.items() if k != "appDefinition"}
        case.update(suite="compiler-suite", source={"sourceKey": "suite", "inspectVersion": "22"},
                    flags=[], directories=["suite"])
        with patch("worker.completed_paths", wraps=completed_paths) as completed:
            self.assertEqual(self.measure(case), ("build", 1))
        completed.assert_called_once_with(self.root / "evidence/ninja.log")
        self.assertEqual(Path("evidence/ninja.log").read_bytes(), (self.work / ".ninja_log").read_bytes())
        configure = next(args for args, _, _ in self.commands if args[0] == "cmake" and "-S" in args)
        self.assertFalse(any(arg.startswith(("-DARCH=", "-DENDIAN=")) for arg in configure))
        self.assertIn("-DHAVE_RE_COMP:BOOL=NO", configure)
        for _, env, _ in self.commands:
            self.assertFalse(any(k.startswith("CMAKE_") and k.endswith(("_COMPILER_LAUNCHER", "_LINKER_LAUNCHER"))
                                 for k in env))
        self.assertIn("-DHAVE_LIB_RT:BOOL=NO", configure)
        self.assertFalse(any(arg.startswith(("-DTEST_SUITE_RUN_BENCHMARKS=", "-DTEST_SUITE_EXTRA_")) for arg in configure))
        self.assertIn("-DTEST_SUITE_COLLECT_COMPILE_TIME=OFF", configure)
        self.assertIn("-Xlinker -fixup_chains", Path("evidence/toolchain.cmake").read_text())
        self.assertIn('set(CMAKE_OSX_DEPLOYMENT_TARGET "26.2")', Path("evidence/toolchain.cmake").read_text())
        self.assertIn('set(CMAKE_SYSTEM_PROCESSOR "aarch64")', Path("evidence/toolchain.cmake").read_text())
        for registry in ("PACKAGE_REGISTRY", "SYSTEM_PACKAGE_REGISTRY"):
            self.assertIn(f'set(CMAKE_FIND_USE_{registry} "FALSE")', Path("evidence/toolchain.cmake").read_text())
        for _, env, _ in self.commands:
            self.assertFalse({"CMAKE_INCLUDE_PATH", "CMAKE_LIBRARY_PATH", "CMAKE_FRAMEWORK_PATH",
                              "CMAKE_PROGRAM_PATH", "CMAKE_APPBUNDLE_PATH", "CMAKE_INSTALL_PREFIX",
                              "CMAKE_CROSSCOMPILING_EMULATOR", "CMAKE_POLICY_VERSION_MINIMUM",
                              "CMAKE_INSTALL_MODE", "CMAKE_APPLE_SILICON_PROCESSOR"} & env.keys())
            self.assertFalse(any(k.startswith("CMAKE_") and k.endswith((
                "_IMPLICIT_LINK_DIRECTORIES_EXCLUDE", "_IMPLICIT_LINK_LIBRARIES_EXCLUDE")) for k in env))
        self.assertEqual(Path("evidence/executables/suite/a").read_bytes(), b"a")
        self.assertFalse(Path("evidence/executables/suite/b").exists())
        self.assertIn("suite/a.byproduct", Path("evidence/cmake-reply/target-a.json").read_text())
        self.assertFalse(Path("evidence/executables/suite/a.byproduct").exists())

    def test_compiler_suite_keeps_native_rejected_configuration(self):
        case = {k: v for k, v in self.case.items() if k != "appDefinition"}
        case.update(suite="compiler-suite", source={"sourceKey": "suite", "inspectVersion": "22"},
                    flags=[], directories=["suite"])
        self.fail_stage = "configure"
        self.assertEqual(self.measure(case), ("configure", 1))
        self.assertEqual(Path("evidence/CMakeCache.txt").read_text(), "native application cache\n")
        self.assertEqual(Path("evidence/CMakeConfigureLog.yaml").read_text(), "---\nevents: []\n")
        self.assertFalse(any(args[0] == "ninja" for args, _, _ in self.commands))

    def test_compiler_suite_rejects_undeclared_driver_interface(self):
        case = {k: v for k, v in self.case.items() if k != "appDefinition"}
        definition = dict(case["linkerDefinition"])
        del definition["clangLinkInterface"]
        case.update(suite="compiler-suite", source={"sourceKey": "suite", "inspectVersion": "22"},
                    linkerDefinition=definition, flags=[], directories=["suite"])
        self.assertEqual(self.measure(case), ("infrastructure", 1))
        self.assertFalse(any(args[0] == "cmake" for args, _, _ in self.commands))
        self.assertIn("unsupported compiler driver linker interface", Path("evidence/worker.log").read_text())

    def test_compiler_suite_forwards_selected_flags(self):
        case = {k: v for k, v in self.case.items() if k != "appDefinition"}
        case.update(suite="compiler-suite", source={"sourceKey": "suite", "inspectVersion": "22"},
                    flags=["-O2", "-flto=thin"], directories=["suite"])
        self.assertEqual(self.measure(case), ("build", 1))
        configure = next(args for args, _, _ in self.commands if args[0] == "cmake" and "-S" in args)
        for kind in ("C", "CXX", "EXE_LINKER"):
            self.assertIn(f"-DTEST_SUITE_EXTRA_{kind}_FLAGS=-O2 -flto=thin", configure)

    def test_public_sdk_and_open_tools_on_macos_use_pinned_packages(self):
        case = dict(self.case, host="macos", sdkDefinition={"assembly": {"kind": "archive"}},
                    compilerDefinition=dict(self.case["compilerDefinition"], package="llvmPackages_22.clang-unwrapped"),
                    linkerDefinition=dict(self.case["linkerDefinition"], package="llvmPackages_22.lld"))
        self.assertEqual(self.measure(case), (None, 0))
        self.assertTrue(Path("evidence/sdk.nar").is_file())
        self.assertFalse(any(args[0] == "/usr/bin/xcrun" for args, _, _ in self.commands))
        self.assertFalse(Path("evidence/xcode.txt").exists())

    def test_public_sdk_with_installed_tools_checks_xcode_not_native_sdk(self):
        case = dict(self.case, host="macos", sdkDefinition={"assembly": {"kind": "archive"}})
        self.assertEqual(self.measure(case), (None, 0))
        self.assertTrue(Path("evidence/xcode.txt").is_file())
        self.assertTrue(Path("evidence/sdk.nar").is_file())
        self.assertFalse(Path("evidence/sdk-build.txt").exists())
        self.assertFalse(any(args[0] == "/usr/bin/xcrun" and "--show-sdk-path" in args
                             for args, _, _ in self.commands))

    def test_open_compiler_suite_on_macos_keeps_selected_llvm(self):
        case = {k: v for k, v in self.case.items() if k != "appDefinition"}
        case.update(host="macos", sdkDefinition={"assembly": {"kind": "archive"}},
                    compilerDefinition=dict(self.case["compilerDefinition"], package="llvmPackages_22.clang-unwrapped"),
                    linkerDefinition=dict(self.case["linkerDefinition"], package="llvmPackages_22.lld"),
                    suite="compiler-suite", source={"sourceKey": "suite", "inspectVersion": "22"},
                    flags=[], directories=["suite"])
        self.assertEqual(self.measure(case), ("build", 1))
        toolchain = Path("evidence/toolchain.cmake").read_text()
        self.assertIn(str(self.root / "store/lit-llvm-22/bin/llvm-ar"), toolchain)
        self.assertIn("--ld-path=" + str(self.root / "store/llvm22-upstream/bin/ld64.lld"), toolchain)
        self.assertFalse(any(args[0] == "/usr/bin/xcrun" for args, _, _ in self.commands))

    def test_native_reference_rejects_wrong_pinned_sdk_build(self):
        self.sdk_build = "unexpected"
        case = dict(self.case, sdk="native-reference", host="macos")
        self.assertEqual(self.measure(case), ("setup", 1))
        self.assertIn("wrong SDK build", Path("evidence/worker.log").read_text())

    def test_apple_compiler_suite_uses_only_native_tools(self):
        case = {k: v for k, v in self.case.items() if k != "appDefinition"}
        case.update(sdk="native-reference", host="macos", compiler="apple-clang", linker="apple-modern",
                    compilerDefinition=self.case["compilerDefinition"],
                    linkerDefinition={"executable": "ld", "versionArgs": ["-ld_new", "-v"], "clangLinkInterface": "driver", "linkFlags": ["-Wl,-ld_new"]},
                    suite="compiler-suite", source={"sourceKey": "suite", "inspectVersion": "22"},
                    flags=[], directories=["suite"])
        self.assertEqual(self.measure(case), ("build", 1))
        self.assertIn("-Wl,-ld_new", Path("evidence/toolchain.cmake").read_text())
        self.assertIn("Apple ld selected -ld_new", Path("evidence/linker-version.txt").read_text())
        self.assertNotIn("-Xlinker -fixup_chains", Path("evidence/toolchain.cmake").read_text())
        self.assertFalse(any(args[:2] == ["nix", "build"] and "lit-llvm-" in args[-1]
                             for args, _, _ in self.commands))
        self.assertTrue(all("RC_UUID_SALT" not in env
                            for _, env, _ in self.commands))
        hashes = next(args for args, _, _ in self.commands if args[0] == "sha256sum")
        self.assertEqual(hashes[1:], ["/native/bin/" + name for name in
                                     ("clang", "clang++", "ld", "ar", "ranlib", "strip")])

    def test_rejected_swift_project_keeps_native_tool_identities(self):
        case = dict(self.case, products=["executable", "payload.tar"], sdk="isim", target="simulator", triple="x86_64-apple-ios17.0-simulator", source={"sourceKey": "isim"}, appDefinition={
            "kind": "xcode-project", "directory": "fixture",
            "leaf": "Demo", "container": "Demo.xcodeproj", "scheme": "Demo",
            "configuration": "Release", "builderPackage": "isim-distribution", "swiftPackage": "swift-624",
        })
        (self.root / "store/source-isim/source/fixture").mkdir(parents=True)
        ld = self.root / "store/llvm22-upstream/bin/ld64.lld"
        with patch("worker.shutil.which", return_value=str(ld)):
            self.assertEqual(self.measure(case), ("build", 1))
        build = next((args, env) for args, env, _ in self.commands if args[0].endswith("/bin/isim") and args[1] == "build")
        self.assertEqual(build[1]["ISIM_SDK"], str(self.root / "store/sdk-isim-simulator"))
        self.assertNotIn("ISIM_PACKAGE_CACHE", build[1])
        self.assertEqual(build[1]["CLANG_MODULE_CACHE_PATH"], str(self.work / "clang-module-cache"))
        self.assertEqual(build[1]["ISIM_SWIFT_TOOLCHAIN"], str(self.root / "store/swift-624"))
        self.assertEqual(build[0][build[0].index("-package-cache") + 1], str(self.work / "packages"))
        self.assertEqual(build[0][build[0].index("-derivedDataPath") + 1], str(self.work / "derived"))
        self.assertNotIn("-o", build[0])
        self.assertEqual(build[1]["ISIM_MIN_IOS"], "17.0")
        self.assertIn("IPHONEOS_DEPLOYMENT_TARGET=17.0", build[0])
        self.assertIn("OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign -Xlinker -fixup_chains", build[0])
        self.assertIn("-disableAutomaticPackageResolution", build[0])
        for name in ("builder.nar", "sdk.nar", "swift.nar", "tools.sha256"):
            self.assertTrue((Path("evidence") / name).is_file())
        self.assertFalse(Path("evidence/executable").exists())
        hashes = next(args for args, _, _ in self.commands if args[0] == "sha256sum")
        self.assertIn(str(self.root / "store/isim-distribution/bin/isim"), hashes)
        self.assertIn(str(self.root / "store/swift-624/bin/swift-frontend"), hashes)
        self.assertFalse(any(args[1:] == ["toolchain", "status"]
                             for args, _, _ in self.commands))

    def test_project_rejects_copied_build_cache_and_aliased_product(self):
        case = dict(self.case, products=["executable", "payload.tar"], sdk="isim",
                    target="simulator", triple="x86_64-apple-ios17.0-simulator",
                    source={"sourceKey": "isim"}, appDefinition={
                        "kind": "xcode-project", "directory": "fixture", "leaf": "Demo",
                        "container": "Demo.xcodeproj", "scheme": "Demo",
                        "configuration": "Release", "builderPackage": "isim-distribution",
                    })
        (self.root / "store/source-isim/source/fixture").mkdir(parents=True)
        ld = self.root / "store/llvm22-upstream/bin/ld64.lld"
        original = self.fake_run

        def copied_cache(args, **kwargs):
            result = original(args, **kwargs)
            if args[0] == "cp":
                (self.work / "derived").mkdir()
            return result

        with patch.object(self, "fake_run", side_effect=copied_cache):
            self.assertEqual(self.measure(case), ("infrastructure", 1))
        self.assertIn("reserved build or package cache path", Path("evidence/worker.log").read_text())
        self.assertFalse(any(args[0].endswith("/bin/isim") for args, _, _ in self.commands))
        (self.work / "derived").rmdir()
        outside = self.root / "prebuilt.app"
        outside.mkdir()
        (outside / "Demo").write_bytes(b"not freshly built")

        def aliased_product(args, **kwargs):
            result = original(args, **kwargs)
            if args[0].endswith("/bin/isim") and args[1] == "build":
                (self.work / "derived").mkdir()
                (self.work / "derived/Demo.app").symlink_to(outside, target_is_directory=True)
                return subprocess.CompletedProcess(args, 0)
            return result

        with patch.object(self, "fake_run", side_effect=aliased_product), \
             patch("worker.shutil.which", return_value=str(ld)):
            self.assertEqual(self.measure(case), ("infrastructure", 1))
        self.assertIn("project product is missing or aliases another path", Path("evidence/worker.log").read_text())
        self.assertFalse(Path("evidence/executable").exists())

    def test_apple_project_uses_native_fresh_package_controls(self):
        self.sdk_build = "unconstrained-simulator-build"
        (self.root / "store/source-isim/source/fixture").mkdir(parents=True)
        case = dict(self.case, products=["executable", "payload.tar"], sdk="native-reference", host="macos", target="simulator", triple="x86_64-apple-ios17.0-simulator",
                    compiler="apple-clang", linker="apple-modern",
                    compilerDefinition=self.case["compilerDefinition"],
                    linkerDefinition={"executable": "ld", "versionArgs": ["-ld_new", "-v"], "clangLinkInterface": "driver",
                                      "linkFlags": ["-Wl,-ld_new"]},
                    source={"sourceKey": "isim"}, appDefinition={
                        "kind": "xcode-project", "directory": "fixture", "leaf": "Demo",
                        "container": "Demo.xcodeproj", "scheme": "Demo", "configuration": "Release",
                        "builderPackage": "isim-distribution", "swiftPackage": "swift-624"})
        self.assertEqual(self.measure(case), ("build", 1))
        args, env, _ = next(c for c in self.commands if c[0][0] == "/usr/bin/xcodebuild" and c[0][-1] == "build")
        self.assertIn(["/usr/bin/xcodebuild", "-version"], [argv for argv, _, _ in self.commands])
        self.assertIn(["/usr/bin/xcrun", "--sdk", "iphonesimulator", "--find", "clang"],
                      [argv for argv, _, _ in self.commands])
        self.assertIn(["/usr/bin/xcrun", "--sdk", "iphonesimulator", "--find", "ld"],
                      [argv for argv, _, _ in self.commands])
        self.assertIn("-disablePackageRepositoryCache", args)
        self.assertIn("-disableAutomaticPackageResolution", args)
        self.assertEqual(args[args.index("-clonedSourcePackagesDirPath") + 1], str(self.work / "packages"))
        self.assertEqual(args[args.index("-derivedDataPath") + 1], str(self.work / "derived"))
        self.assertIn("IPHONEOS_DEPLOYMENT_TARGET=17.0", args)
        self.assertIn("ARCHS=x86_64", args)
        self.assertEqual(args[args.index("-destination") + 1], "generic/platform=iOS Simulator")
        self.assertEqual(args[args.index("-sdk") + 1], "iphonesimulator")
        self.assertIn("OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign -Wl,-ld_new", args)
        self.assertEqual(Path("evidence/sdk-build.txt").read_text().strip(), self.sdk_build)
        self.assertFalse(any(k.startswith("ISIM_") for k in env))
        for _, child_env, _ in self.commands:
            self.assertNotIn("XCODE_XCCONFIG_FILE", child_env)
            self.assertNotIn("TOOLCHAINS", child_env)
            self.assertEqual(child_env["DEVELOPER_DIR"], str(self.root / "store"))

    def test_apple_project_collects_native_reported_product_directory(self):
        (self.root / "store/source-isim/source/fixture").mkdir(parents=True)
        case = dict(self.case, products=["executable", "payload.tar"], sdk="native-reference",
                    host="macos", target="device", triple="arm64-apple-ios26.2",
                    compiler="apple-clang", linker="apple-modern",
                    linkerDefinition={"executable": "ld", "clangLinkInterface": "driver",
                                      "linkFlags": ["-Wl,-ld_new"]},
                    source={"sourceKey": "isim"}, appDefinition={
                        "kind": "xcode-project", "directory": "fixture", "leaf": "Demo",
                        "container": "Demo.xcodeproj", "scheme": "Demo", "configuration": "Release",
                        "builderPackage": "isim-distribution"})
        products = self.work / "derived/custom/products"
        bundle = products / "Demo.app"
        original = self.fake_run

        def native_build(args, **kwargs):
            if args[0] == "/usr/bin/xcodebuild" and args[-1] == "build":
                bundle.mkdir(parents=True)
                (bundle / "Demo").write_bytes(b"native executable")
                return subprocess.CompletedProcess(args, 0)
            if args[0] == "/usr/bin/xcodebuild" and "-showBuildSettings" in args:
                self.assertIn("-json", args)
                kwargs["stdout"].write(json.dumps([
                    {"buildSettings": {"FULL_PRODUCT_NAME": "Demo.app",
                                       "TARGET_BUILD_DIR": str(products)}},
                    {"buildSettings": {"FULL_PRODUCT_NAME": "Other.framework",
                                       "TARGET_BUILD_DIR": str(products)}}
                ]).encode())
                return subprocess.CompletedProcess(args, 0)
            return original(args, **kwargs)

        with patch.object(self, "fake_run", side_effect=native_build):
            self.assertEqual(self.measure(case), (None, 0))
        self.assertEqual(Path("evidence/executable").read_bytes(), b"native executable")
        self.assertTrue(Path("evidence/xcode-build-settings.json").is_file())

    def test_apple_project_device_selection_uses_matching_native_destination(self):
        (self.root / "store/source-isim/source/fixture").mkdir(parents=True)
        case = dict(self.case, products=["executable", "payload.tar"], sdk="native-reference",
                    host="macos", target="device", triple="arm64-apple-ios26.2",
                    compiler="apple-clang", linker="apple-modern",
                    linkerDefinition={"executable": "ld", "clangLinkInterface": "driver",
                                      "linkFlags": ["-Wl,-ld_new"]},
                    source={"sourceKey": "isim"}, appDefinition={
                        "kind": "xcode-project", "directory": "fixture", "leaf": "Demo",
                        "container": "Demo.xcodeproj", "scheme": "Demo", "configuration": "Release",
                        "builderPackage": "isim-distribution"})
        self.assertEqual(self.measure(case), ("build", 1))
        args, _, _ = next(c for c in self.commands if c[0][0] == "/usr/bin/xcodebuild" and c[0][-1] == "build")
        self.assertEqual(args[args.index("-sdk") + 1], "iphoneos")
        self.assertEqual(args[args.index("-destination") + 1], "generic/platform=iOS")
        self.assertIn("ARCHS=arm64", args)
        self.assertIn("IPHONEOS_DEPLOYMENT_TARGET=26.2", args)

    def test_lld_site_uses_same_scratch_tools_and_virtual_paths(self):
        store = self.root / "store"
        for package, executable in (("lit-llvm-22", "llvm-mc"),
                                    ("lit-llvm-22", "llvm-tblgen"),
                                    ("llvm22-upstream", "ld64.lld")):
            directory = store / package / "bin"
            directory.mkdir(parents=True, exist_ok=True)
            (directory / executable).touch()
        source = store / "source-lit22/source/lld/test/MachO"
        source.mkdir(parents=True)
        (source / "a.s").touch()
        case = {k: v for k, v in self.case.items() if k in ("linker", "linkerDefinition")}
        case.update(host="linux", suite="lit", project="lld", directory="MachO", tests=None,
                    source={"sourceKey": "lit22", "inspectVersion": "22", "release": "llvmorg-22.1.0"})
        self.assertEqual(self.measure(case), (None, 0))
        tools = self.work / "build/bin"
        for executable in ("llvm-mc", "llvm-config", "llvm-tblgen", "ld64.lld"):
            self.assertTrue((tools / executable).is_symlink())
        effective = Path("evidence/lit.site.cfg.py").read_text()
        compile(effective, "lit.site.cfg.py", "exec")
        self.assertEqual(effective, (self.work / "build/tools/lld/test/lit.site.cfg.py").read_text())
        self.assertIn(f'config.llvm_tools_dir = lit_config.substitute(path(r"{tools}"))', effective)
        configure = next(args for args, _, _ in self.commands if args[:2] == ["nix", "develop"])
        self.assertIn(".#llvm-site-shell-22", configure)
        self.assertIn("-DLLVM_ENABLE_PROJECTS=lld", configure)
        self.assertIn(f"-DLLVM_TABLEGEN={store / 'lit-llvm-22/bin/llvm-tblgen'}", configure)
        self.assertEqual(configure[configure.index("-S") + 1], str(source.parents[2] / "llvm"))
        self.assertNotIn("-DLLVM_DIR=", " ".join(configure))
        self.assertNotIn("config.environment.update", effective)
        self.assertFalse((self.work / "build/tools/lld/test/MachO").exists())
        self.assertTrue(any("--show-tests" in args and args[-1] == str(self.work / "build/tools/lld/test/MachO")
                            for args, _, _ in self.commands))
        self.assertTrue(Path("evidence/lit.json").is_file())
        self.assertTrue(Path("evidence/discovered.txt").is_file())
        self.assertIn(str(store / "llvm22-upstream"), json.loads(Path("evidence/llvm-tools.json").read_text()))
        self.assertFalse(Path("evidence/linker.sha256").exists())

    def test_clang_uses_same_native_inventory_overlay_across_releases(self):
        store = self.root / "store"
        for package, names in (
                ("lit-llvm-22", ("llvm-mc", "clang", "llvm-tblgen")),
                ("llvm18-clang", ("clang", "clang++", "llvm-config", "llvm-tblgen"))):
            directory = store / package / "bin"
            directory.mkdir(parents=True)
            for name in names:
                (directory / name).touch()
        resources = store / "llvm18-clang/lib/clang/18/include"
        resources.mkdir(parents=True)
        source = store / "source-lit22/source/clang/test/CodeGen"
        source.mkdir(parents=True)
        (source / "a.c").touch()
        case = {k: v for k, v in self.case.items() if k in ("compiler", "compilerDefinition")}
        case.update(host="linux", suite="lit", project="clang", directory="CodeGen", tests=["a.c"],
                    compiler="llvm18-clang",
                    compilerDefinition=case["compilerDefinition"] | {"release": "18.1.8"},
                    source={"sourceKey": "lit22", "inspectVersion": "22", "release": "llvmorg-22.1.0"})
        self.assertEqual(self.measure(case, {"llvm18-clang", "source-lit22", "lit-llvm-22",
                                             "llvm-site-shell-22"}), (None, 0))
        tools = self.work / "build/bin"
        for name in ("clang", "clang++"):
            self.assertEqual((tools / name).readlink(), store / "llvm18-clang/bin" / name)
        self.assertEqual((tools / "llvm-config").readlink(), store / "lit-llvm-22/bin/llvm-config")
        self.assertEqual((tools / "llvm-tblgen").readlink(), store / "lit-llvm-22/bin/llvm-tblgen")
        self.assertEqual((tools / "llvm-mc").readlink(), store / "lit-llvm-22/bin/llvm-mc")
        self.assertEqual(Path("evidence/clang-resource-dir.txt").read_text().strip(),
                         str(resources.parent))
        self.assertEqual(Path("evidence/clang-version.txt").read_text().strip(), "clang version 18.1.8")
        self.assertIn(str(store / "llvm18-clang"), json.loads(Path("evidence/llvm-tools.json").read_text()))
        lit_commands = [(args, env) for args, env, _ in self.commands
                        if args[0] == "python3" and args[1].endswith("/lit.py")]
        self.assertEqual(len(lit_commands), 2)
        for _, env in lit_commands:
            self.assertEqual(env["CLANG"], str(tools / "clang"))
        configure = next(args for args, _, _ in self.commands if args[:2] == ["nix", "develop"])
        self.assertIn(".#llvm-site-shell-22", configure)
        self.assertIn("-DLLVM_ENABLE_PROJECTS=clang", configure)
        self.assertFalse(any(arg.startswith(("-DLLVM_INCLUDE_TESTS=", "-DLLVM_BUILD_TESTS=",
                                             "-DCLANG_INCLUDE_TESTS=", "-DLLVM_DEFAULT_TARGET_TRIPLE="))
                             for arg in configure))
        self.assertTrue(any(arg.startswith("-DLLVM_HOST_TRIPLE=") for arg in configure))
        self.assertTrue(any("--show-tests" in args and args[-1] == str(self.work / "build/tools/clang/test/CodeGen/a.c")
                            for args, _, _ in self.commands))
        self.assertTrue(Path("evidence/discovered.txt").is_file())

    def test_classic_uses_immutable_helpers_and_native_make_path(self):
        upstream = self.root / "store/source-ld64/source/unit-tests"
        for name in ("bin", "include", "test-cases/weak_import-r"):
            (upstream / name).mkdir(parents=True)
        case = {k: v for k, v in self.case.items() if k in
                ("compiler", "compilerDefinition", "linker", "linkerDefinition")}
        case.update(host="linux", suite="classic-ld64", target="x86_64-apple-macos11.0",
                    tests=["weak_import-r"],
                    source={"sourceKey": "ld64", "inspectVersion": "22"})
        case.update(linker="cctools", linkerDefinition={"executable": "aarch64-apple-darwin14-ld"})
        with patch.dict(os.environ, {"LD_UNIT_TEST_CONCURRENCY": "99"}):
            self.assertEqual(self.measure(case, {"source-ld64", "llvm22-clang", "cctools", "lit-llvm-22"}), (None, 0))
        for name in ("bin", "include"):
            self.assertEqual((self.work / "unit-tests" / name).readlink(), upstream / name)
        copies = [args for args, _, _ in self.commands if args[0] == "cp"]
        self.assertEqual(copies, [["cp", "-R", str(upstream / "test-cases/weak_import-r"),
                                  str(self.work / "unit-tests/test-cases")]])
        args, env, cwd = next(c for c in self.commands if c[0][0] == "timeout")
        self.assertIn(f"BUILT_PRODUCTS_DIR={self.work}/bin", args)
        self.assertFalse({"MAKEFLAGS", "MFLAGS", "GNUMAKEFLAGS", "MAKEOVERRIDES", "MAKEFILES"} & env.keys())
        self.assertEqual(env["LD_UNIT_TEST_CONCURRENCY"], "2")
        self.assertEqual(env["PATH"], os.environ["PATH"])
        self.assertEqual(cwd, self.work / "unit-tests/test-cases")
        self.assertTrue(Path("evidence/make-recursive.txt").is_file())

    def test_manifest_inventory_rejects_unsafe_entries(self):
        root = Path("evidence")
        (root / "file").write_text("original")
        write_manifest(root)
        for name in ("line\nbreak", "back\\slash", "carriage\rreturn"):
            with self.subTest(name=name):
                path = root / name
                path.touch()
                for operation in (write_manifest, verify_manifest):
                    with self.assertRaises(ValueError):
                        operation(root)
                path.unlink()
        (root / "symlink").symlink_to("file")
        for operation in (write_manifest, verify_manifest):
            with self.assertRaises(ValueError):
                operation(root)

    def test_shared_manifest_agrees_with_native_sha256sum(self):
        root = Path("evidence")
        (root / "nested").mkdir()
        (root / "nested/SHA256SUMS").write_text("nested")
        (root / "file").write_text("original")
        (root / "a space").write_text("space")
        write_manifest(root)
        names = ["./a space", "./file", "./nested/SHA256SUMS"]
        native = subprocess.check_output(["sha256sum", "--", *names], cwd=root)
        self.assertEqual((root / "SHA256SUMS").read_bytes(), native)
        self.assertEqual(set(verify_manifest(root)), {"a space", "file", "nested/SHA256SUMS"})
        write_manifest(root)
        self.assertEqual(set(verify_manifest(root)), {"file", "nested/SHA256SUMS"})
        (root / "file").write_text("changed")
        with self.assertRaises(ValueError):
            verify_manifest(root)


if __name__ == "__main__":
    unittest.main()
