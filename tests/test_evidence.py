"""Independent fixture tests for the real evidence reader."""
import json
import plistlib
import subprocess
import tarfile
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from verify import application, regression, digest, read_evidence, verify_manifest, product_matches, diagnose_differences, source_identity, validate_payload, verified_relink_object, link_environment_matches, fixed_public_sdk_matches, ios_target, main


def cmake_reply(reply):
    """Representative native codemodel with a byproduct and unrelated target."""
    reply.mkdir(parents=True)
    targets = []
    for name, kind, paths in (
        ("a", "EXECUTABLE", ["suite/a", "suite/a.byproduct"]),
        ("b", "EXECUTABLE", ["suite/b"]),
        ("helper", "EXECUTABLE", ["tools/helper"]),
        ("lib", "STATIC_LIBRARY", ["suite/lib.a"]),
    ):
        filename = "target-" + name + ".json"
        targets.append({"id": name, "jsonFile": filename})
        (reply / filename).write_text(json.dumps({"id": name, "type": kind,
            "paths": {"source": str(Path(paths[0]).parent)},
            "nameOnDisk": name, "artifacts": [{"path": path} for path in paths]}))
    (reply / "codemodel.json").write_text(json.dumps({"kind": "codemodel",
        "version": {"major": 2, "minor": 0}, "configurations": [{"targets": targets}]}))
    (reply / "index-test.json").write_text(json.dumps({"reply": {
        "codemodel-v2": {"jsonFile": "codemodel.json"}}}))


def canonical_member(member):
    """Use the worker envelope contract for synthetic archive fixtures."""
    member.mtime = member.uid = member.gid = 0
    member.uname = member.gname = ""
    return member


class EvidenceTests(unittest.TestCase):
    def test_cmake_selection_follows_source_directory_not_output_path(self):
        from ninja_evidence import executable_paths
        reply = self.root / "cmake-reply"
        cmake_reply(reply)
        for name, source, output in (("a", "suite/nested", "bin/a"),
                                     ("helper", "suite-other", "suite/helper")):
            path = reply / f"target-{name}.json"
            target = json.loads(path.read_text())
            target["paths"]["source"] = source
            target["artifacts"] = [{"path": output}]
            path.write_text(json.dumps(target))
        self.assertEqual(executable_paths(reply, ["suite"]), ["bin/a", "suite/b"])

    def test_fixed_public_sdk_does_not_require_a_direct_object(self):
        other = self.root.parent / "other"
        other.mkdir()
        for root in (self.root, other):
            (root / "sdk.nar").write_bytes(b"same SDK")
        public = {"sdkDefinition": {"assembly": {"kind": "archive"}}}
        for product in ("main.o", "executable", "executables/suite/a"):
            a, b = ((root, {product: "verified"}) for root in (self.root, other))
            self.assertTrue(fixed_public_sdk_matches(public, a, b))
        self.assertIsNone(fixed_public_sdk_matches({"sdkDefinition": {}}, a, b))
        self.assertIsNone(fixed_public_sdk_matches(public, a, (other, {"main.o": None})))
        (other / "sdk.nar").write_bytes(b"different SDK")
        self.assertFalse(fixed_public_sdk_matches(public, a, b))
        (other / "sdk.nar").unlink()
        self.assertIsNone(fixed_public_sdk_matches(public, a, b))

    def test_native_sdk_policy_follows_the_selected_case(self):
        from verify import apple_sdk_name, validate_xcode

        policy = {"xcodeVersion": "26.3", "xcodeBuild": "17C529",
                  "iosSDKVersion": "26.2",
                  "sdkBuilds": {"iphoneos": "device-build", "iphonesimulator": "sim-build"}}
        (self.root / "xcode.txt").write_text("Xcode 26.3\nBuild version 17C529\n")
        (self.root / "sdk-version.txt").write_text("26.2\n")
        for triple, sdkname, build in (
            ("arm64-apple-ios17.0", "iphoneos", "device-build"),
            ("arm64-apple-ios17.0-simulator", "iphonesimulator", "sim-build"),
            ("x86_64-apple-ios17.0-simulator", "iphonesimulator", "sim-build"),
        ):
            with self.subTest(triple=triple):
                self.assertEqual(apple_sdk_name(triple), sdkname)
                case = {"host": "macos", "triple": triple}
                (self.root / "sdk-build.txt").write_text(build)
                validate_xcode(self.root, policy, case)
                (self.root / "sdk-build.txt").write_text("wrong-build")
                with self.assertRaisesRegex(ValueError, "wrong SDK build"):
                    validate_xcode(self.root, policy, case)
                # The installed tools can also target an independent public SDK.
                validate_xcode(self.root, policy, case | {"sdkDefinition": {"assembly": {}}})

    def test_shared_target_parser(self):
        for triple, expected in (
            ("arm64-apple-ios17.0", ("arm64", "17.0", "")),
            ("x86_64-apple-ios17.4-simulator", ("x86_64", "17.4", "-simulator")),
            ("arm64-apple-ios18-simulator", ("arm64", "18", "-simulator")),
        ):
            with self.subTest(triple=triple):
                self.assertEqual(ios_target(triple), expected)
        for triple in ("arm64-apple-macos17.0", "arm64-apple-ios", "arm64-apple-ios17.0-extra"):
            with self.assertRaisesRegex(ValueError, "invalid iOS target triple"):
                ios_target(triple)

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve() / "result"
        self.root.mkdir()
        self.identity = {"commit": "abc", "run": "1", "attempt": "2", "plan": "hash"}
        self.case = {"id": "fixture", "host": "linux"}
        self.record = {"identity": self.identity, "case": self.case["id"], "replica": 1, "exit": 0, "stage": None}
        self.write_record()
        (self.root / "worker.log").write_text("native output\n")
        (self.root / "host.txt").write_text("Linux 6.14.0 x86_64\n")
        (self.root / "object").write_bytes(b"test object")
        self.manifest()

    def write_record(self, **changes):
        (self.root / "measurement.json").write_text(json.dumps(self.record | changes))

    def manifest(self):
        files = sorted((p for p in self.root.rglob("*") if p.is_file() and p != self.root / "SHA256SUMS"),
                       key=lambda p: p.relative_to(self.root).as_posix())
        (self.root / "SHA256SUMS").write_text("".join(f"{digest(p)}  ./{p.relative_to(self.root)}\n" for p in files))

    def read(self):
        return read_evidence(self.root, self.case, 1, self.identity)

    def invalid(self):
        with self.assertRaises((OSError, ValueError, KeyError, TypeError)):
            self.read()

    def application_input_files(self):
        for name in ("tools.sha256", "linker.sha256"):
            (self.root / name).write_text("a" * 64 + "  /native/bin/tool\n")
        for name in ("sdk.nar", "builder.nar", "swift.nar"):
            (self.root / name).write_text("sha256-" + "A" * 43 + "=\n")

    def test_shared_manifest(self):
        self.assertIn("object", verify_manifest(self.root))

    def test_valid(self):
        self.assertEqual(self.read()["exit"], 0)

    def test_missing_result(self):
        self.root = self.root / "missing"
        self.assertIsNone(self.read())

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
        (self.root / "a" / "SHA256SUMS").write_text("nested checksum file")
        self.manifest()
        self.assertIn("a/object", verify_manifest(self.root))
        self.assertIn("a/SHA256SUMS", verify_manifest(self.root))

    def test_missing_file(self):
        (self.root / "object").unlink()
        self.invalid()

    def test_missing_manifest(self):
        (self.root / "SHA256SUMS").unlink()
        self.invalid()

    def test_wrong_attempt_even_with_valid_hashes(self):
        self.write_record(identity=self.identity | {"attempt": "1"})
        self.manifest()
        self.invalid()

    def test_wrong_replica_even_with_valid_hashes(self):
        for replica in (2, True, 1.0):
            self.write_record(replica=replica)
            self.manifest()
            self.invalid()

    def test_measured_host_must_match_plan_even_with_valid_hashes(self):
        (self.root / "host.txt").write_text("Darwin 25.0.0 arm64\n")
        self.manifest()
        with self.assertRaisesRegex(ValueError, "wrong measured host"):
            self.read()
        self.case["host"] = "macos"
        self.assertEqual(self.read()["exit"], 0)
        (self.root / "host.txt").write_text("Darwin\n")
        self.manifest()
        with self.assertRaisesRegex(ValueError, "wrong measured host"):
            self.read()

    def test_fresh_evidence_cannot_include_relink_provenance(self):
        marker = self.root / "relink-input.json"
        marker.write_text(json.dumps({"origin": "other", "replica": 1, "sha256": "hash"}))
        self.manifest()
        with self.assertRaisesRegex(ValueError, "relink evidence in fresh measurement"):
            self.read()
        self.assertEqual(read_evidence(self.root, self.case, 1, self.identity, relink=True)["exit"], 0)
        marker.unlink()
        self.write_record(exit=1, stage="relink-input")
        self.manifest()
        with self.assertRaisesRegex(ValueError, "relink evidence in fresh measurement"):
            self.read()
        self.assertEqual(read_evidence(self.root, self.case, 1, self.identity, relink=True)["exit"], 1)
        self.write_record(exit=1, stage="compile")
        self.manifest()
        with self.assertRaisesRegex(ValueError, "compilation stage in relink measurement"):
            read_evidence(self.root, self.case, 1, self.identity, relink=True)

    def test_wrong_case_even_with_valid_hashes(self):
        self.write_record(case="other")
        self.manifest()
        self.invalid()

    def test_failure_stage_must_match_exit(self):
        for changes in ({"exit": 1}, {"stage": "compile"}, {"exit": 1, "stage": ""}):
            with self.subTest(changes=changes):
                self.write_record(**changes)
                self.manifest()
                self.invalid()
        self.write_record(exit=1, stage="compile")
        self.manifest()
        self.assertEqual(self.read()["stage"], "compile")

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

    def test_empty_worker_log(self):
        (self.root / "worker.log").write_text("")
        self.manifest()
        self.invalid()

    def test_invalid_exit(self):
        self.write_record(exit=-1)
        self.manifest()
        self.invalid()


    def test_invalid_plan_inventory_rejected_before_reading_evidence(self):
        for cases, assigned in (
            (["a", "a"], ["a"]),
            (["a"], ["a", "a"]),
            (["a", "b"], ["a"]),
            (["a"], ["a", "b"]),
            (["a"], ["b"]),
        ):
            with self.subTest(cases=cases, assigned=assigned):
                plan = {"cases": [{"id": cid} for cid in cases],
                        "shards": [{"id": str(i), "caseIds": [cid]} for i, cid in enumerate(assigned)]}
                with patch("verify.check_run", return_value=self.identity), \
                     patch("verify.read_json", side_effect=[{}, plan]), \
                     patch("verify.read_evidence") as read:
                    with self.assertRaisesRegex(ValueError, "duplicate or missing planned cases"):
                        main()
                    read.assert_not_called()

    def test_comparison_inventory_uses_declared_and_native_products(self):
        cases = [{"id": "direct", "ref": "apple", "products": ["main.o", "executable"]},
                 {"id": "apple", "ref": "apple", "products": ["main.o", "executable"]},
                 {"id": "suite", "ref": "native-suite", "host": "linux", "suite": "compiler-suite"},
                 {"id": "native-suite", "ref": "native-suite", "host": "macos", "suite": "compiler-suite"}]
        plan = {"cases": cases, "shards": [{"id": "shard", "caseIds": [c["id"] for c in cases]}]}

        def read(root, case, replica, identity, *, relink=False):
            return {"exit": 0, "replica": replica}

        def outcome(case, data, lock):
            # No direct product survived. CMake inventories differ between
            # replicas and between the candidate and native reference.
            names = {"suite": ["executables/a", "executables/b"],
                     "native-suite": ["executables/a", "executables/c"]}
            products = names.get(case["id"], [])
            return {"status": "complete",
                    "sha256": dict.fromkeys(products[data["replica"] - 1:data["replica"]])}

        with patch("verify.check_run", return_value=self.identity), \
             patch("verify.read_json", side_effect=[{}, plan]), \
             patch("verify.read_evidence", side_effect=read), \
             patch("verify.verified_outcome", side_effect=outcome), \
             patch("verify.Path", side_effect=lambda p: self.root / p if p == "report" else Path(p)):
            main()
        rows = json.loads((self.root / "report/results.json").read_text())["observations"]
        self.assertEqual(rows["direct"]["independentMatches"], dict.fromkeys(["main.o", "executable"]))
        self.assertEqual(rows["suite"]["independentMatches"], dict.fromkeys(["executables/a", "executables/b"]))
        for case, names in (("direct", ["main.o", "executable"]),
                            ("suite", ["executables/a", "executables/b", "executables/c"])):
            self.assertEqual(rows[case]["referenceMatches"], [
                {"candidateReplica": i, "appleReplica": j, "matches": dict.fromkeys(names)}
                for i in (1, 2) for j in (1, 2)])

    def test_independent_outcome_differences_compare_inputs_without_common_products(self):
        cases = [{"id": cid, "ref": cid} for cid in ("outcome", "inventory", "partial", "same", "missing")]
        plan = {"cases": cases, "shards": [{"id": "shard", "caseIds": [c["id"] for c in cases]}]}
        complete = {"status": "complete", "stage": None, "exit": 0, "sha256": {"executables/a": "a"}}
        failed = {"status": "build-failed", "stage": "build", "exit": 1, "sha256": {"executables/a": None}}
        replicas = {
            "outcome": [complete, failed],
            "inventory": [complete, complete | {"sha256": {"executables/b": "b"}}],
            "partial": [failed, failed | {"sha256": {"executables/a": "a"}}],
            "same": [failed, failed],
            "missing": [complete, {"status": "missing"}],
        }

        def read(root, case, replica, identity, *, relink=False):
            return {"exit": 0, "replica": replica}

        def outcome(case, data, lock):
            return replicas[case["id"]][data["replica"] - 1]

        with patch("verify.check_run", return_value=self.identity), \
             patch("verify.read_json", side_effect=[{}, plan]), \
             patch("verify.read_evidence", side_effect=read), \
             patch("verify.verified_outcome", side_effect=outcome), \
             patch("verify.Path", side_effect=lambda p: self.root / p if p == "report" else Path(p)), \
             patch("verify.independent_input_matches", return_value={"sdk.nar": False}) as inputs:
            with self.assertRaises(SystemExit):
                main()
        self.assertEqual(inputs.call_count, 3)
        rows = json.loads((self.root / "report/results.json").read_text())["observations"]
        for cid in ("outcome", "inventory", "partial"):
            self.assertEqual(rows[cid]["independentInputMatches"], {"sdk.nar": False})
            self.assertTrue(all(match is None for match in rows[cid]["independentMatches"].values()))
        for cid in ("same", "missing"):
            self.assertNotIn("independentInputMatches", rows[cid])

    def test_reference_and_isolation_reuse_only_identical_artifact_pairs(self):
        cases = [{"id": "candidate", "ref": "apple", "products": ["executable"]},
                 {"id": "apple", "ref": "apple", "products": ["executable"]}]
        plan = {"cases": cases, "shards": [{"id": "shard", "caseIds": ["candidate", "apple"]}],
                "isolationPairs": [{"left": "apple", "right": "candidate", "changed": ["sdk", "host"]}]}
        outcome = {"status": "complete", "sha256": {"executable": "same-hash"}}
        with patch("verify.check_run", return_value=self.identity), \
             patch("verify.read_json", side_effect=[{}, plan]), \
             patch("verify.read_evidence", return_value={"exit": 0}), \
             patch("verify.verified_outcome", return_value=outcome), \
             patch("verify.Path", side_effect=lambda p: self.root / p if p == "report" else Path(p)), \
             patch("verify.equal", return_value=True) as compare:
            main()
            self.assertEqual(compare.call_count, 6)
            pairs = {tuple(sorted(p.parent.name for p in call.args)) for call in compare.call_args_list}
            self.assertEqual(pairs, {
                ("result-apple-1", "result-apple-2"), ("result-candidate-1", "result-candidate-2"),
                *((f"result-apple-{i}", f"result-candidate-{j}") for i in (1, 2) for j in (1, 2)),
            })
            # A second invocation must not reuse previous verification results.
            compare.reset_mock()
            with patch("verify.read_json", side_effect=[{}, plan]):
                main()
            self.assertEqual(compare.call_count, 6)
        report = json.loads((self.root / "report/results.json").read_text())
        self.assertEqual(len(report["observations"]["candidate"]["referenceMatches"]), 4)
        self.assertEqual(len(report["isolationComparisons"][0]["replicas"]), 4)

    def test_isolation_difference_compares_shared_original_input_records(self):
        base = {"ref": "apple", "products": ["executable"], "source": {"sourceKey": "fixture"},
                "appDefinition": {"kind": "direct"}}
        cases = [base | {"id": "candidate", "host": "linux", "sdkDefinition": {"assembly": {}}},
                 base | {"id": "apple", "host": "macos", "sdkDefinition": {}}]
        plan = {"cases": cases, "shards": [{"id": "shard", "caseIds": ["candidate", "apple"]}],
                "isolationPairs": [{"left": "apple", "right": "candidate", "changed": ["host", "sdk"]}]}
        outcome = {"status": "complete", "sha256": {"executable": "hash"}}
        records = {"host.txt": False, "linker.sha256": None, "source.nar": True, "tools.sha256": False}
        with patch("verify.check_run", return_value=self.identity), \
             patch("verify.read_json", side_effect=[{}, plan]), \
             patch("verify.read_evidence", return_value={"exit": 0}), \
             patch("verify.verified_outcome", return_value=outcome), \
             patch("verify.Path", side_effect=lambda p: self.root / p if p == "report" else Path(p)), \
             patch("verify.product_matches", side_effect=lambda a, b, *args, **kwargs:
                   {"executable": a[0].name.split("-")[1] == b[0].name.split("-")[1]}), \
             patch("verify.input_matches", return_value=records) as compare:
            main()
        self.assertEqual(compare.call_count, 4)
        self.assertTrue(all(call.args[2] == sorted(records) for call in compare.call_args_list))
        rows = json.loads((self.root / "report/results.json").read_text())["isolationComparisons"][0]["replicas"]
        self.assertEqual(len(rows), 4)
        for row in rows:
            self.assertEqual(row["inputMatches"], records)
            self.assertEqual(row["matches"], {"executable": False})
            self.assertIsNone(row["fixedSdkMatches"])

    def test_measurement_report_survives_native_comparison_failure(self):
        case = {"id": "a", "ref": "a", "products": ["executable"]}
        plan = {"cases": [case], "shards": [{"id": "shard", "caseIds": ["a"]}]}
        outcome = {"status": "complete", "sha256": {"executable": "hash"}}
        report = self.root / "report" / "results.json"
        with patch("verify.check_run", return_value=self.identity), \
             patch("verify.read_json", side_effect=[{}, plan]), \
             patch("verify.read_evidence", return_value={"exit": 0}), \
             patch("verify.verified_outcome", return_value=outcome), \
             patch("verify.Path", side_effect=lambda p: self.root / p if p == "report" else Path(p)), \
             patch("verify.product_matches", side_effect=OSError("native cmp failed")):
            with self.assertRaisesRegex(OSError, "native cmp failed"):
                main()
        saved = json.loads(report.read_text())
        self.assertTrue(saved["allSelectedMeasured"])
        self.assertFalse(saved["comparisonsComplete"])
        self.assertEqual(saved["observations"], {"a": {"replicas": [outcome, outcome]}})

    def test_relink_provenance_failure_retains_native_exit(self):
        cases = [{"id": cid, "ref": cid, "products": ["main.o", "executable"]}
                 for cid in ("a", "b")]
        relinks = [{"id": "ab", "destination": "a", "origin": "b"},
                   {"id": "ba", "destination": "b", "origin": "a"}]
        plan = {"cases": cases, "shards": [{"id": "shard", "caseIds": ["a", "b"]}],
                "relinks": relinks, "relinkPairs": [{"left": "a", "right": "b"}]}

        def read(root, case, replica, identity, *, relink=False):
            return {"exit": int(case["id"] in ("ab", "ba"))}

        def outcome(case, data, lock):
            return {"status": "build-failed" if data["exit"] else "complete",
                    "exit": data["exit"], "sha256": {"main.o": "hash"}}

        with patch("verify.check_run", return_value=self.identity), \
             patch("verify.read_json", side_effect=[{}, plan]), \
             patch("verify.read_evidence", side_effect=read), \
             patch("verify.verified_outcome", side_effect=outcome), \
             patch("verify.Path", side_effect=lambda p: self.root / p if p == "report" else Path(p)), \
             patch("verify.product_matches", return_value={"executable": None}) as compare, \
             patch("verify.verified_relink_object", side_effect=ValueError("wrong origin")):
            main()
        saved = json.loads((self.root / "report/results.json").read_text())
        self.assertTrue(saved["allSelectedMeasured"])
        self.assertTrue(saved["comparisonsComplete"])
        for request in relinks:
            self.assertEqual(saved["sharedObjectRelinks"][request["id"]]["replicas"],
                             [{"status": "invalid", "detail": "wrong origin", "exit": 1}] * 2)
        comparisons = saved["sharedObjectComparisons"][0]["comparisons"]
        self.assertEqual([(row["leftReplica"], row["rightReplica"]) for row in comparisons],
                         [(1, 1), (1, 2), (2, 1), (2, 2)])
        self.assertTrue(all(row["leftObjectAcrossLinkers"] == row["rightObjectAcrossLinkers"]
                            == {"executable": None} for row in comparisons))
        # Exactly one comparison per origin replica across linkers, while
        # preserving every within-linker cross-object comparison.
        routes = [(call.args[0][0].name, call.args[1][0].name)
                  for call in compare.call_args_list]
        self.assertEqual(len(routes), 16)
        for i in (1, 2):
            self.assertEqual(routes.count((f"result-a-{i}", f"result-ba-{i}")), 1)
            self.assertEqual(routes.count((f"result-ab-{i}", f"result-b-{i}")), 1)
            for j in (1, 2):
                self.assertEqual(routes.count((f"result-a-{i}", f"result-ab-{j}")), 1)
                self.assertEqual(routes.count((f"result-ba-{i}", f"result-b-{j}")), 1)

    def test_independent_mismatch_preserves_raw_input_record_comparisons(self):
        from verify import independent_input_matches
        other = self.root.parent / "other"
        other.mkdir()
        for root in (self.root, other):
            (root / "source.nar").write_text("same source")
            (root / "sdk.nar").write_text("same SDK")
            (root / "tools.sha256").write_text("a" * 64 + "  /native/bin/clang\n")
        (other / "sdk.nar").write_text("different SDK")
        (other / "tools.sha256").write_text("a" * 64 + "  /other/bin/clang\n")
        (self.root / "linker.sha256").write_text("a" * 64 + "  /native/bin/ld\n")
        a, b = ((root, {"executable": "verified"}) for root in (self.root, other))
        expected = {"host.txt": None, "source.nar": True, "sdk.nar": False,
                    "tools.sha256": False, "linker.sha256": None}
        case = {"host": "linux"}
        self.assertEqual(independent_input_matches(case, a, b), expected)
        self.assertEqual(independent_input_matches(case, b, a), expected)
        # CMake's actual toolchain is a required input, not an optional
        # filename maintained separately by the comparison route.
        (self.root / "toolchain.cmake").write_text("set(CMAKE_OSX_SYSROOT /one)")
        (other / "toolchain.cmake").write_text("set(CMAKE_OSX_SYSROOT /two)")
        self.assertEqual(independent_input_matches(case | {"suite": "compiler-suite"}, a, b),
                         expected | {"toolchain.cmake": False})
        self.assertEqual(independent_input_matches(case, a, b), expected)
        # Existing native observations are compared as raw bytes, without
        # becoming required inputs or inferring causes from probe text.
        for root in (self.root, other):
            (root / "compiler-version.txt").write_text("same version")
            (root / "link-driver.txt").write_text("same linker invocation")
        (self.root / "compile-driver-0.txt").write_text("one driver invocation")
        (other / "linker-version.txt").write_text("one recorded linker version")
        (self.root / "compile-driver-99.txt").write_text("undeclared step")
        direct = case | {"compilerDefinition": {"compileSteps": [["{compiler}"]]}}
        probes = expected | {"compiler-version.txt": True, "linker-version.txt": None}
        self.assertEqual(independent_input_matches(direct, a, b),
                         probes | {"link-driver.txt": True, "compile-driver-0.txt": None})
        (self.root / "CMakeCache.txt").write_text("one cache")
        (other / "CMakeCache.txt").write_text("other cache")
        self.assertEqual(independent_input_matches(case | {"suite": "compiler-suite"}, a, b),
                         probes | {"toolchain.cmake": False, "CMakeCache.txt": False})
        (self.root / "xcode-build-settings.json").write_text("one native settings record")
        self.assertEqual(independent_input_matches(case | {"appDefinition": {"kind": "xcode-project"}}, a, b),
                         probes | {"xcode-build-settings.json": None})

    def test_independent_product_equality(self):
        other = self.root.parent / "other"
        other.mkdir()
        for root, object_bytes in ((self.root, b"first"), (other, b"second")):
            (root / "object").write_bytes(object_bytes)
            (root / "executable").write_bytes(b"identical executable")
        a, b = ((root, {p: digest(root / p) for p in ("object", "executable")})
                for root in (self.root, other))
        self.assertEqual(product_matches(a, b, ("object", "executable")),
                         {"object": False, "executable": True})
        self.assertEqual(product_matches(a, (other, {}), ("object", "executable")),
                         {"object": None, "executable": None})
        # An existing file is not eligible unless its evidence was validated.
        self.assertEqual(product_matches(a, (other, b[1] | {"executable": None}), ("object", "executable")),
                         {"object": False, "executable": None})

    def test_diagnostics_only_for_unique_confirmed_mismatches(self):
        other = self.root.parent / "other"
        other.mkdir()
        for root, contents in ((self.root, b"first"), (other, b"second")):
            (root / "main.o").write_bytes(contents)
            (root / "executable").write_bytes(b"same")
            (root / "payload.tar").write_bytes(contents)
        names = ("main.o", "executable", "payload.tar")
        a, b = ((root, {p: digest(root / p) for p in names}) for root in (self.root, other))
        differences = {}
        report = self.root.parent / "report"
        with patch("verify.subprocess.run") as run:
            self.assertEqual(product_matches(a, (other, {}), names, differences),
                             dict.fromkeys(names))
            diagnose_differences(report, differences)
            run.assert_not_called()
        self.assertEqual(product_matches(a, a, names, differences), dict.fromkeys(names, True))
        self.assertFalse(differences)
        expected = {"main.o": False, "executable": True, "payload.tar": False}
        self.assertEqual(product_matches(a, b, names, differences), expected)
        self.assertEqual(product_matches(b, a, names, differences), expected)
        self.assertEqual(len(differences), 2)

        def native(argv, **kwargs):
            kwargs["stdout"].write(b"native output\n")
            return subprocess.CompletedProcess(argv, 1 if argv[0] in ("nix", "diff", "cmp") else 0)
        with patch.dict("os.environ", {"LC_ALL": "de_DE.UTF-8", "TZ": "Australia/Sydney",
                                       "TAR_OPTIONS": "--gzip"}), \
                patch("verify.subprocess.run", side_effect=native) as run:
            diagnose_differences(report, differences)
        for call in run.call_args_list:
            self.assertEqual(call.kwargs["env"]["LC_ALL"], "C")
            self.assertEqual(call.kwargs["env"]["TZ"], "UTC")
            self.assertNotIn("TAR_OPTIONS", call.kwargs["env"])
        commands = [c.args[0] for c in run.call_args_list]
        self.assertEqual(sum(c[0] == "nix" for c in commands), 2)
        self.assertEqual(sum(c[0] == "llvm-objdump" for c in commands), 8)
        self.assertEqual(sum(c[0] == "llvm-readobj" for c in commands), 2)
        self.assertEqual(sum(c[0] == "llvm-nm" for c in commands), 2)
        self.assertEqual(sum(c[0] == "diff" for c in commands), 8)
        self.assertEqual(sum(c[0] == "llvm-dwarfdump" and all(flag in c for flag in
                             ("--debug-info", "--debug-line", "--debug-str", "--debug-line-str"))
                             for c in commands), 2)
        self.assertEqual(sum(c[0] == "tar" and "--numeric-owner" in c
                             and "--full-time" in c for c in commands), 2)
        self.assertEqual(sum(c[:5] == ["cmp", "-l", "-n", "65536", "--"] for c in commands), 2)
        self.assertEqual(sum(c[:2] == ["cmp", "--"] for c in commands), 2)
        self.assertEqual(sum("--sections" in c and "--relocations" in c and "--section-data" in c
                             for c in commands), 2)
        self.assertEqual(sum("--private-headers" in c and "--disassemble" in c and "--reloc" in c
                             for c in commands), 2)
        self.assertFalse(any("--file-headers" in c or "--section-headers" in c for c in commands))
        self.assertEqual(sum("--unwind-info" in c for c in commands), 2)
        self.assertEqual(sum(all(flag in c for flag in ("--bind", "--indirect-symbols",
                                                       "--weak-bind", "--rebase")) for c in commands), 2)
        self.assertEqual(sum(all(flag in c for flag in ("--chained-fixups", "--dyld-info",
                                                       "--exports-trie")) for c in commands), 2)
        for key, pair in differences.items():
            directory = report / "diagnostics" / "-".join(key)
            data = json.loads((directory / "commands.json").read_text())
            self.assertEqual(data["inputs"], [{"sha256": sha, "path": str(path)} for sha, path in pair])
            self.assertEqual(data["commands"][0]["exit"], 1)
            self.assertTrue((directory / "diffoscope.txt").is_file())
            self.assertTrue((directory / "byte-offsets.txt").is_file())
            self.assertTrue((directory / "first-difference.txt").is_file())
            for name in ("llvm-nm", "llvm-readobj", "llvm-objdump", "unwind", "bindings", "dyld-fixups", "dwarf"):
                self.assertEqual((directory / f"{name}.diff").exists(), key[0] == "macho")
            self.assertEqual((directory / "tar-members.diff").exists(), key[0] == "archive")

    def test_archive_diagnostics_show_member_mode_difference(self):
        import io
        other = self.root.parent / "other"
        other.mkdir()
        for root, mode in ((self.root, 0o644), (other, 0o755)):
            with tarfile.open(root / "payload.tar", "w") as archive:
                member = tarfile.TarInfo("Demo.app/resource")
                member.mode, member.size = mode, 1
                archive.addfile(member, io.BytesIO(b"x"))
        a, b = ((root, {"payload.tar": digest(root / "payload.tar")})
                for root in (self.root, other))
        differences = {}
        self.assertEqual(product_matches(a, b, ("payload.tar",), differences), {"payload.tar": False})
        native_run = subprocess.run

        def native(argv, **kwargs):
            if argv[0] in ("tar", "cmp", "diff"):
                return native_run(argv, **kwargs)
            return subprocess.CompletedProcess(argv, 0)

        report = self.root.parent / "report"
        with patch("verify.subprocess.run", side_effect=native):
            diagnose_differences(report, differences)
        directory = report / "diagnostics" / "-".join(next(iter(differences)))
        delta = (directory / "tar-members.diff").read_text()
        self.assertIn("-rw-r--r--", delta)
        self.assertIn("-rwxr-xr-x", delta)
        self.assertIn("Demo.app/resource", delta)
        self.assertEqual(digest(a[0] / "payload.tar"), a[1]["payload.tar"])
        self.assertEqual(digest(b[0] / "payload.tar"), b[1]["payload.tar"])

    def test_diagnostics_locate_difference_beyond_verbose_prefix(self):
        other = self.root.parent / "other"
        other.mkdir()
        for root, suffix in ((self.root, b"a"), (other, b"b")):
            (root / "payload.tar").write_bytes(b"x" * 65536 + suffix)
        a, b = ((root, {"payload.tar": digest(root / "payload.tar")})
                for root in (self.root, other))
        differences = {}
        self.assertEqual(product_matches(a, b, ("payload.tar",), differences), {"payload.tar": False})
        native_run = subprocess.run

        def native(argv, **kwargs):
            if argv[0] == "cmp":
                return native_run(argv, **kwargs)
            return subprocess.CompletedProcess(argv, 0)

        report = self.root.parent / "report"
        with patch("verify.subprocess.run", side_effect=native):
            diagnose_differences(report, differences)
        directory = report / "diagnostics" / "-".join(next(iter(differences)))
        self.assertIn("65537", (directory / "first-difference.txt").read_text())
        self.assertEqual((directory / "byte-offsets.txt").read_bytes(), b"")

    def test_diagnostic_representatives_independent_of_comparison_order(self):
        roots = {}
        for name, content in (("a", b"first"), ("z", b"first"),
                              ("b", b"second"), ("y", b"second")):
            root = self.root / name
            root.mkdir()
            binary = root / "main.o"
            binary.write_bytes(content)
            roots[name] = (root, {"main.o": digest(binary)})
        comparisons = [(roots["z"], roots["y"]), (roots["a"], roots["b"]),
                       (roots["y"], roots["a"])]
        forward, backward = {}, {}
        for a, b in comparisons:
            self.assertEqual(product_matches(a, b, ("main.o",), forward), {"main.o": False})
        for a, b in reversed(comparisons):
            self.assertEqual(product_matches(b, a, ("main.o",), backward), {"main.o": False})
        self.assertEqual(forward, backward)
        expected = tuple(sorted((hashes["main.o"], root / "main.o")
                                for root, hashes in (roots["a"], roots["b"])))
        self.assertEqual(list(forward.values()), [expected])

    def test_diagnostic_failure_does_not_change_matches(self):
        other = self.root.parent / "other"
        other.mkdir()
        (self.root / "main.o").write_bytes(b"first")
        (other / "main.o").write_bytes(b"second")
        a, b = ((root, {"main.o": digest(root / "main.o")}) for root in (self.root, other))
        differences = {}
        matches = product_matches(a, b, ("main.o",), differences)
        report = self.root.parent / "report"
        with patch("verify.subprocess.run", side_effect=subprocess.TimeoutExpired("tool", 1)) as run:
            diagnose_differences(report, differences)
        self.assertEqual(matches, {"main.o": False})
        self.assertEqual(run.call_count, 17)
        directory = report / "diagnostics" / "-".join(next(iter(differences)))
        data = json.loads((directory / "commands.json").read_text())
        self.assertTrue(all("error" in command for command in data["commands"]))
        self.assertFalse((directory / "llvm-nm.diff").exists())

    def test_relink_verifier_rejects_wrong_origin_or_modified_object(self):
        other = self.root.parent / "origin"
        other.mkdir()
        for root in (self.root, other):
            (root / "main.o").write_bytes(b"original")
        sha = digest(other / "main.o")
        original = (other, {"main.o": sha})
        result = {"status": "complete", "sha256": {"main.o": sha}}
        record = {"origin": "linux", "replica": 1, "sha256": sha}
        path = self.root / "relink-input.json"
        path.write_text(json.dumps(record))
        verified_relink_object(self.root, result, "linux", 1, original)
        for replica in (2, True, 1.0):
            with self.subTest(replica=replica):
                path.write_text(json.dumps(record | {"replica": replica}))
                with self.assertRaisesRegex(ValueError, "relink object"):
                    verified_relink_object(self.root, result, "linux", 1, original)
        path.write_text(json.dumps(record))
        (self.root / "main.o").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "relink object"):
            verified_relink_object(self.root, result, "linux", 1, original)
        with self.assertRaisesRegex(ValueError, "complete relink"):
            verified_relink_object(self.root, {"status": "complete"}, "linux", 1, original)
        for status in ("build-failed", "invalid", "unavailable"):
            with self.subTest(status=status):
                with self.assertRaisesRegex(ValueError, "relink products have no verified origin"):
                    verified_relink_object(self.root, {"status": status, "sha256": {
                        "main.o": None, "executable": sha}}, "linux", 1, original)
                verified_relink_object(self.root, {"status": status, "sha256": {
                    "main.o": None, "executable": None}}, "linux", 1, original)

    def test_fixed_link_environment_requires_matching_actual_inputs(self):
        other = self.root.parent / "other"
        other.mkdir()
        for root in (self.root, other):
            for name in ("sdk.nar", "linker.sha256", "tools.sha256"):
                (root / name).write_bytes(b"same input")
        a, b = ((root, {"executable": "hash"}) for root in (self.root, other))
        case = {"host": "linux"}
        self.assertTrue(link_environment_matches(case, a, b))
        (other / "sdk.nar").write_bytes(b"other SDK")
        self.assertFalse(link_environment_matches(case, a, b))
        self.assertIsNone(link_environment_matches(case, a, (other, {})))
        (other / "linker.sha256").unlink()
        # Unknown takes precedence over a known different SDK for this
        # aggregate fixed-environment check; no comparisons are needed.
        with patch("verify.equal", side_effect=AssertionError("unnecessary cmp")) as compare:
            self.assertIsNone(link_environment_matches(case, a, b))
            compare.assert_not_called()
        (other / "sdk.nar").write_bytes(b"same input")
        self.assertIsNone(link_environment_matches(case, a, b))
        (other / "linker.sha256").write_bytes(b"same input")
        self.assertTrue(link_environment_matches(case, a, b))

    def test_current_attempt_measurement_paths(self):
        from verify import artifact_name, measurement_name, result_root

        identity = {"attempt": "12"}
        self.assertEqual(artifact_name("linux-3", 2, identity), "shard-12-linux-3-2")
        self.assertEqual(artifact_name("{linux-3,macos-1}", 2, identity),
                         "shard-12-{linux-3,macos-1}-2")
        self.assertEqual(measurement_name("case-a", 2), "result-case-a-2")
        self.assertEqual(result_root("linux-3", "case-a", 2, identity),
                         Path("results/shard-12-linux-3-2/result-case-a-2"))
        self.assertEqual(result_root("linux-3", "case-a", 2, identity, relink=True),
                         Path("results/relink-12-linux-3-2/result-case-a-2"))

    def test_fixed_link_environment_uses_native_application_inputs(self):
        other = self.root.parent / "other"
        other.mkdir()
        case = {"host": "macos"}
        a, b = ((root, {"executable": "verified"}) for root in (self.root, other))
        for root in (self.root, other):
            for name in ("tools.sha256", "linker.sha256", "sdk-version.txt", "sdk-build.txt", "xcode.txt"):
                (root / name).write_text("same native identity")
        self.assertTrue(link_environment_matches(case, a, b))
        (other / "sdk-build.txt").write_text("different build")
        self.assertFalse(link_environment_matches(case, a, b))
        (other / "xcode.txt").unlink()
        with patch("verify.equal") as compare:
            self.assertIsNone(link_environment_matches(case, a, b))
            compare.assert_not_called()

    def test_ninja_completion_requires_native_header_and_complete_records(self):
        from ninja_evidence import completed_paths

        log = self.root / "ninja.log"
        self.assertEqual(completed_paths(log), set())
        log.write_text("")
        self.assertEqual(completed_paths(log), set())
        for version in (5, 6, 7):
            with self.subTest(version=version):
                log.write_text(f"# ninja log v{version}\n0\t1\t0\tsuite/a\t123\n"
                               "1\t2\t0\tsuite/b\t456")
                self.assertEqual(completed_paths(log), {"suite/a"})
        for header in ("not a Ninja log", "# ninja log v99"):
            log.write_text(header + "\n0\t1\t0\tsuite/a\t123\n")
            with self.assertRaisesRegex(ValueError, "unsupported Ninja log header"):
                completed_paths(log)
        for row in ("garbage\t1\t0\tsuite/a\t123", "0\t1\t0\tsuite/a\tnot-a-hash"):
            log.write_text("# ninja log v7\n" + row + "\n")
            with self.assertRaisesRegex(ValueError, "malformed Ninja completion record"):
                completed_paths(log)

    def test_native_cmake_inventory_excludes_byproducts_and_unselected_targets(self):
        case = {"suite": "compiler-suite", "sdk": "public", "host": "linux", "directories": ["suite"], "triple": "arm64-apple-ios26.2"}
        cmake_reply(self.root / "cmake-reply")
        (self.root / "ninja.log").write_text("# ninja log v5\n0\t1\t0\tsuite/a\t123\n")
        (self.root / "executables/suite").mkdir(parents=True)
        (self.root / "executables/suite/a").write_bytes(b"completed")
        self.application_input_files()
        for name in ("toolchain.cmake", "CMakeCache.txt"):
            (self.root / name).write_text("native evidence\n")
        self.manifest()
        data = {"root": self.root, "manifest": verify_manifest(self.root), "stage": "build", "exit": 1}
        with patch("verify.inspect_unsigned") as inspect:
            result = application(case, data)
            self.assertEqual(result["status"], "build-failed")
            self.assertEqual(result["stage"], "build")
            self.assertEqual(result["sha256"], {
                "executables/suite/a": digest(self.root / "executables/suite/a"),
                "executables/suite/b": None})
            inspect.assert_called_once()
        with self.assertRaisesRegex(ValueError, "missing native CMake cache"):
            application(case, data | {"manifest": {k: v for k, v in data["manifest"].items()
                                                    if k != "CMakeCache.txt"}})
        # Collection failure cannot erase already verified native outputs.
        with patch("verify.inspect_unsigned"):
            result = application(case, data | {"stage": "collect"})
        self.assertEqual(result["status"], "unavailable")
        self.assertEqual(result["sha256"]["executables/suite/a"], digest(self.root / "executables/suite/a"))
        # A completed Ninja edge missing its retained product is invalid.
        (self.root / "executables/suite/a").unlink()
        self.manifest()
        data["manifest"] = verify_manifest(self.root)
        result = application(case, data)
        self.assertEqual(result["status"], "invalid")
        self.assertIn("executables/suite/a", result["productErrors"])
        # A produced but uncompleted or auxiliary output is not an executable observation.
        (self.root / "executables/suite/a.byproduct").write_bytes(b"auxiliary")
        self.manifest()
        data["manifest"] = verify_manifest(self.root)
        with self.assertRaisesRegex(ValueError, "wrong retained executable inventory"):
            application(case, data)

    def test_public_sdk_on_macos_requires_public_sdk_evidence(self):
        self.application_input_files()
        case = {"host": "macos", "sdkDefinition": {"assembly": {"kind": "archive"}},
                "products": ["main.o"], "triple": "arm64-apple-ios17.0"}
        data = {"root": self.root, "manifest": dict.fromkeys(("tools.sha256", "main.o"), "hash"),
                "stage": None, "exit": 0}
        with self.assertRaisesRegex(ValueError, "missing application inputs"):
            application(case, data)
        data["manifest"]["sdk.nar"] = "hash"
        with patch("verify.inspect_unsigned"):
            self.assertEqual(application(case, data)["status"], "complete")

    def test_public_sdk_with_installed_tools_requires_xcode_and_public_sdk_evidence(self):
        self.application_input_files()
        case = {"host": "macos", "sdkDefinition": {"assembly": {"kind": "archive"}},
                "compilerDefinition": {"executable": "clang"},
                "products": ["main.o"], "triple": "arm64-apple-ios17.0"}
        data = {"root": self.root, "manifest": dict.fromkeys(("tools.sha256", "main.o", "sdk.nar"), "hash"),
                "stage": None, "exit": 0}
        with self.assertRaisesRegex(ValueError, "missing application inputs"):
            application(case, data)
        data["manifest"]["xcode.txt"] = "hash"
        (self.root / "xcode.txt").write_text("Xcode 26.3\nBuild version 17C529\n")
        with patch("verify.inspect_unsigned"):
            self.assertEqual(application(case, data)["status"], "complete")
        (self.root / "xcode.txt").write_text("Xcode 26.3\nBuild version wrong\n")
        with self.assertRaisesRegex(ValueError, "wrong Xcode version"):
            application(case, data)

    def test_native_project_products_require_unambiguous_original_settings(self):
        self.application_input_files()
        case = {"host": "macos", "triple": "arm64-apple-ios17.0",
                "appDefinition": {"kind": "xcode-project", "leaf": "Demo"},
                "products": ["executable", "payload.tar"]}
        (self.root / "xcode.txt").write_text("Xcode 26.3\nBuild version 17C529\n")
        (self.root / "sdk-version.txt").write_text("26.2\n")
        (self.root / "sdk-build.txt").write_text("23C57\n")
        manifest = dict.fromkeys(("tools.sha256", "xcode.txt", "sdk-version.txt", "sdk-build.txt"), "hash")
        failed = {"root": self.root, "manifest": manifest, "stage": "build", "exit": 1}
        self.assertEqual(application(case, failed)["status"], "build-failed")
        data = failed | {"stage": "package", "manifest": manifest | {"executable": "hash"}}
        with self.assertRaisesRegex(ValueError, "missing native application settings"):
            application(case, data)
        data["manifest"]["xcode-build-settings.json"] = "hash"
        settings = self.root / "xcode-build-settings.json"
        row = {"buildSettings": {"FULL_PRODUCT_NAME": "Demo.app",
                                 "TARGET_BUILD_DIR": "/native/derived/Build/Products"}}
        for rows in ([], [row, row]):
            settings.write_text(json.dumps(rows))
            with self.assertRaisesRegex(ValueError, "ambiguous or missing native application settings"):
                application(case, data)
        settings.write_text(json.dumps([{"buildSettings": row["buildSettings"] |
                                         {"TARGET_BUILD_DIR": "relative/path"}}]))
        with self.assertRaisesRegex(ValueError, "invalid native application product directory"):
            application(case, data)
        settings.write_text(json.dumps([row]))
        with patch("verify.inspect_unsigned"):
            outcome = application(case, data)
        self.assertEqual(outcome["status"], "unavailable")
        self.assertEqual(outcome["sha256"], {"executable": "hash", "payload.tar": None})

    def test_rejected_project_requires_all_native_inputs(self):
        self.application_input_files()
        case = {"sdk": "isim", "host": "linux", "appDefinition": {"kind": "xcode-project", "builderPackage": "isim-distribution", "swiftPackage": "swift-624"},
                "products": ["executable", "payload.tar"]}
        data = {"root": self.root, "manifest": dict.fromkeys(("tools.sha256", "sdk.nar", "builder.nar"), "hash"),
                "stage": "build", "exit": 1}
        with self.assertRaisesRegex(ValueError, "missing application inputs"):
            application(case, data)
        data["manifest"]["swift.nar"] = "hash"
        self.assertEqual(application(case, data)["status"], "build-failed")

    def test_staged_link_requires_linker_identity_but_retains_object(self):
        self.application_input_files()
        case = {"sdk": "public", "host": "linux", "appDefinition": {}, "products": ["main.o", "executable"],
                "triple": "arm64-apple-ios17.0"}
        data = {"root": self.root, "manifest": dict.fromkeys(("tools.sha256", "sdk.nar", "main.o"), "hash"),
                "stage": "link", "exit": 1}
        with patch("verify.inspect_unsigned"):
            outcome = application(case, data)
            self.assertEqual(outcome["status"], "invalid")
            self.assertEqual(outcome["sha256"], {"main.o": "hash", "executable": None})
            data["manifest"]["linker.sha256"] = "hash"
            self.assertEqual(application(case, data)["status"], "build-failed")
            (self.root / "linker.sha256").write_text("")
            outcome = application(case, data)
            self.assertEqual(outcome["status"], "invalid")
            self.assertEqual(outcome["sha256"], {"main.o": "hash", "executable": None})
            self.assertEqual(outcome["productErrors"], {"link-inputs": "invalid link inputs"})
            data["manifest"]["executable"] = "linked"
            outcome = application(case, data)
            self.assertEqual(outcome["sha256"], {"main.o": "hash", "executable": None})
            self.assertEqual(outcome["productErrors"], {
                "executable": "product retained before successful native stage", "link-inputs": "invalid link inputs"})
            outcome = application(case, data | {"stage": None, "exit": 0})
            self.assertEqual(outcome["productErrors"], {"executable": "invalid link inputs"})
            self.application_input_files()
            with patch("verify.valid_tool_hashes", wraps=__import__("verify").valid_tool_hashes) as check:
                self.assertEqual(application(case, data | {"stage": None, "exit": 0})["sha256"],
                                 {"main.o": "hash", "executable": "linked"})
                self.assertEqual([call.args[0].name for call in check.call_args_list],
                                 ["tools.sha256", "linker.sha256"])

    def test_failed_native_stage_cannot_publish_uncompleted_products(self):
        self.application_input_files()
        case = {"host": "linux", "products": ["main.o", "executable", "payload.tar"],
                "triple": "arm64-apple-ios17.0"}
        data = {"root": self.root, "manifest": dict.fromkeys(
            ("tools.sha256", "sdk.nar", "linker.sha256", "main.o", "executable", "payload.tar"), "hash"),
            "exit": 1}
        with patch("verify.inspect_unsigned") as inspect:
            result = application(case, data | {"stage": "compile"})
            self.assertEqual(result["status"], "invalid")
            self.assertEqual(result["sha256"], dict.fromkeys(case["products"]))
            inspect.assert_not_called()
            result = application(case, data | {"stage": "link"})
            self.assertEqual(result["status"], "invalid")
            self.assertEqual(result["sha256"], {"main.o": "hash", "executable": None, "payload.tar": None})
            inspect.assert_called_once()
            missing = {k: v for k, v in data["manifest"].items() if k != "main.o"}
            result = application(case, data | {"stage": "link", "manifest": missing})
            self.assertEqual(result["productErrors"]["main.o"], "missing completed product")
            project = case | {"products": ["executable", "payload.tar"]}
            result = application(project, data | {"stage": "build", "manifest": missing})
            self.assertEqual(result["status"], "invalid")
            self.assertEqual(result["sha256"], dict.fromkeys(project["products"]))

    def test_invalid_application_input_identities_cannot_supply_products(self):
        self.application_input_files()
        case = {"host": "linux", "products": ["main.o"], "triple": "arm64-apple-ios17.0"}
        data = {"root": self.root, "manifest": dict.fromkeys(
            ("tools.sha256", "sdk.nar", "main.o"), "hash"), "stage": None, "exit": 0}
        for filename, value, error in (
            ("tools.sha256", "", "invalid application tool checksums"),
            ("tools.sha256", "a" * 64 + "  relative/tool\n", "invalid application tool checksums"),
            ("sdk.nar", "not a Nix hash", "invalid application NAR identity"),
        ):
            self.application_input_files()
            (self.root / filename).write_text(value)
            with self.subTest(filename=filename, value=value), patch("verify.inspect_unsigned") as inspect:
                with self.assertRaisesRegex(ValueError, error):
                    application(case, data)
                inspect.assert_not_called()

    def test_invalid_nar_identity_precedence_is_stable(self):
        self.application_input_files()
        case = {"host": "linux", "products": ["executable", "payload.tar"],
                "triple": "arm64-apple-ios17.0", "appDefinition": {
                    "builderPackage": "builder", "swiftPackage": "swift"}}
        for name in ("builder.nar", "sdk.nar", "swift.nar"):
            (self.root / name).write_text("invalid NAR")
        self.manifest()
        data = {"root": self.root, "manifest": verify_manifest(self.root),
                "stage": "build", "exit": 1}
        with self.assertRaisesRegex(ValueError, "invalid application NAR identity: builder.nar"):
            application(case, data)

    def test_common_bundle_name_and_distinct_inventory_contracts(self):
        bundle = self.root / "Demo.app"
        bundle.mkdir()
        (bundle / "Demo").write_bytes(b"executable")
        (self.root / "executable").write_bytes(b"executable")
        (bundle / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Demo"}))
        def archive():
            with tarfile.open(self.root / "payload.tar", "w") as tar:
                tar.add(bundle, arcname=bundle.name, filter=canonical_member)
        archive()
        fixture = {"products": ["main.o", "executable", "payload.tar"], "appDefinition": {"leaf": "Demo"}}
        project = {"products": ["executable", "payload.tar"], "appDefinition": {"leaf": "Demo"}}
        validate_payload(fixture, self.root)
        validate_payload(project, self.root)
        (bundle / "resource.txt").write_text("original project resource")
        archive()
        with self.assertRaisesRegex(ValueError, "wrong payload members"):
            validate_payload(fixture, self.root)
        validate_payload(project, self.root)
        with tarfile.open(self.root / "payload.tar", "a") as tar:
            tar.add(bundle / "resource.txt", arcname="Demo.app/resource.txt", filter=canonical_member)
        for case in (fixture, project):
            with self.assertRaisesRegex(ValueError, "duplicate or empty payload"):
                validate_payload(case, self.root)
        (bundle / "resource.txt").unlink()
        (bundle / "embedded.mobileprovision").write_bytes(b"signed")
        archive()
        for case in (fixture, project):
            with self.assertRaisesRegex(ValueError, "signed application payload"):
                validate_payload(case, self.root)

    def test_payload_executable_comparison_spans_chunks_and_checks_eof(self):
        bundle = self.root / "Demo.app"
        bundle.mkdir()
        original = b"x" * (1024 * 1024) + b"last"
        (bundle / "Demo").write_bytes(original)
        (bundle / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Demo"}))
        with tarfile.open(self.root / "payload.tar", "w") as tar:
            tar.add(bundle, arcname=bundle.name, filter=canonical_member)
        case = {"products": ["executable", "payload.tar"], "appDefinition": {"leaf": "Demo"}}
        (self.root / "executable").write_bytes(original)
        validate_payload(case, self.root)
        for variant in (original[:-1] + b"!", original[:-1], original + b"!"):
            with self.subTest(length=len(variant), last=variant[-1:]):
                (self.root / "executable").write_bytes(variant)
                with self.assertRaisesRegex(ValueError, "payload/executable mismatch"):
                    validate_payload(case, self.root)

    def test_payload_requires_uncompressed_zero_metadata_envelope(self):
        bundle = self.root / "Demo.app"
        bundle.mkdir()
        (bundle / "Demo").write_bytes(b"executable")
        (self.root / "executable").write_bytes(b"executable")
        (bundle / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Demo"}))
        case = {"products": ["executable", "payload.tar"], "appDefinition": {"leaf": "Demo"}}

        def archive(mode="w", field=None):
            def metadata(member):
                canonical_member(member)
                if field and member.name == "Demo.app/Demo":
                    setattr(member, field, 1)
                return member
            with tarfile.open(self.root / "payload.tar", mode, format=tarfile.GNU_FORMAT) as tar:
                tar.add(bundle, arcname=bundle.name, filter=metadata)

        archive()
        validate_payload(case, self.root)
        for field in ("mtime", "uid", "gid"):
            with self.subTest(field=field):
                archive(field=field)
                with self.assertRaisesRegex(ValueError, "noncanonical payload timestamp or ownership"):
                    validate_payload(case, self.root)
        archive(mode="w:gz")
        with self.assertRaises(tarfile.ReadError):
            validate_payload(case, self.root)

    def test_direct_payload_requires_exact_nested_resource_inventory(self):
        bundle = self.root / "Demo.app"
        (bundle / "Settings.bundle/Base.lproj").mkdir(parents=True)
        resource = bundle / "Settings.bundle/Base.lproj/Root.strings"
        resource.write_text("original resource")
        (bundle / "Demo").write_bytes(b"executable")
        (self.root / "executable").write_bytes(b"executable")
        (bundle / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Demo"}))
        case = {"products": ["main.o", "executable", "payload.tar"], "appDefinition": {
            "leaf": "Demo", "resources": [{"destination": "Settings.bundle/Base.lproj/Root.strings"}]}}

        def archive():
            with tarfile.open(self.root / "payload.tar", "w") as tar:
                tar.add(bundle, arcname=bundle.name, filter=canonical_member)

        archive()
        validate_payload(case, self.root)
        (bundle / "extra").mkdir()
        archive()
        with self.assertRaisesRegex(ValueError, "wrong payload members"):
            validate_payload(case, self.root)
        (bundle / "extra").rmdir()
        resource.unlink()
        archive()
        with self.assertRaisesRegex(ValueError, "invalid bundle input"):
            validate_payload(case, self.root)
        resource.symlink_to("../../Info.plist")
        archive()
        with self.assertRaisesRegex(ValueError, "invalid bundle input"):
            validate_payload(case, self.root)

    def test_embedded_binary_classification_uses_packaged_magic(self):
        import io
        from verify import inspect_bundle_members
        binary = bytes.fromhex("cafebabe") + b"original bytes"
        archive = io.BytesIO()
        with tarfile.open(fileobj=archive, mode="w") as tar:
            member = tarfile.TarInfo("Demo.app/embedded")
            member.size = len(binary)
            tar.addfile(member, io.BytesIO(binary))
        archive.seek(0)
        with tarfile.open(fileobj=archive, mode="r:") as tar, \
                patch.dict("os.environ", {"MAGIC": "/custom/magic", "HOME": "/custom/home",
                                          "LC_ALL": "de_DE.UTF-8"}), \
                patch("verify.subprocess.check_output") as native:
            native.return_value = b"compiled Java class data"
            inspect_bundle_members(tar, "Demo.app/Demo")
            native.assert_called_once()
            self.assertEqual(native.call_args.args[0], ["file", "-b", "-"])
            self.assertEqual(native.call_args.kwargs["input"], binary)
            env = native.call_args.kwargs["env"]
            self.assertEqual(env["LC_ALL"], "C")
            self.assertFalse({"MAGIC", "HOME"} & env.keys())
            native.reset_mock()
            native.side_effect = [b"Mach-O universal binary", b"LC_CODE_SIGNATURE"]
            with self.assertRaisesRegex(ValueError, "signed or unreadable embedded Mach-O"):
                inspect_bundle_members(tar, "Demo.app/Demo")
            self.assertEqual(native.call_count, 2)
            self.assertEqual(native.call_args.args[0],
                             ["llvm-objdump", "--macho", "--arch=all", "--private-headers", "-"])
            self.assertEqual(native.call_args.kwargs["input"], binary)

    def test_payload_member_types_and_link_targets(self):
        bundle = self.root / "Demo.app"
        bundle.mkdir()
        (bundle / "Demo").write_bytes(b"executable")
        (self.root / "executable").write_bytes(b"executable")
        (bundle / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Demo"}))
        (bundle / "resource").write_bytes(b"resource")
        case = {"products": ["executable", "payload.tar"], "appDefinition": {"leaf": "Demo"}}

        def archive(*extra):
            with tarfile.open(self.root / "payload.tar", "w") as tar:
                tar.add(bundle, arcname=bundle.name, filter=canonical_member)
                for path, kind, target in extra:
                    member = tarfile.TarInfo(path)
                    member.type = kind
                    member.linkname = target
                    tar.addfile(member)

        archive(("Demo.app/alias", tarfile.SYMTYPE, "resource"),
                ("Demo.app/hard", tarfile.LNKTYPE, "Demo.app/resource"))
        validate_payload(case, self.root)
        # Framework-style aliases through another directory symlink.
        archive(("Demo.app/Versions", tarfile.DIRTYPE, ""),
                ("Demo.app/Versions/A", tarfile.DIRTYPE, ""),
                ("Demo.app/Versions/Current", tarfile.SYMTYPE, "A"),
                ("Demo.app/Current", tarfile.SYMTYPE, "Versions/Current"))
        validate_payload(case, self.root)
        # Lexically this target stays in Demo.app; following the first link
        # before ".." instead reaches outside the bundle.
        archive(("Demo.app/sub", tarfile.DIRTYPE, ""),
                ("Demo.app/sub/up", tarfile.SYMTYPE, ".."),
                ("Demo.app/escape", tarfile.SYMTYPE, "sub/up/../outside"))
        with self.assertRaisesRegex(ValueError, "external payload symlink"):
            validate_payload(case, self.root)
        archive(("Demo.app/a", tarfile.SYMTYPE, "b"),
                ("Demo.app/b", tarfile.SYMTYPE, "a"))
        with self.assertRaisesRegex(ValueError, "cyclic payload symlink"):
            validate_payload(case, self.root)
        for member, error in (
            (("Demo.app/pipe", tarfile.FIFOTYPE, ""), "unsupported payload member type"),
            (("Demo.app/alias", tarfile.SYMTYPE, "/etc/passwd"), "external payload symlink"),
            (("Demo.app/alias", tarfile.SYMTYPE, "../resource"), "external payload symlink"),
            (("Demo.app/hard", tarfile.LNKTYPE, "Demo.app/missing"), "hard link has no regular payload target"),
            (("Demo.app/hard", tarfile.LNKTYPE, "Demo.app"), "hard link has no regular payload target"),
            (("Demo.app/resource/child", tarfile.DIRTYPE, ""), "non-directory payload ancestor"),
        ):
            with self.subTest(member=member):
                archive(member)
                with self.assertRaisesRegex(ValueError, error):
                    validate_payload(case, self.root)

    def test_shared_native_sdk_evidence(self):
        self.application_input_files()
        manifest = dict.fromkeys(("tools.sha256", "toolchain.cmake", "xcode.txt",
                                  "sdk-version.txt", "sdk-build.txt"), "hash")
        data = {"root": self.root, "manifest": manifest, "stage": "configure", "exit": 1}
        case = {"suite": "compiler-suite", "sdk": "native-reference", "host": "macos",
                "triple": "arm64-apple-ios26.2"}
        (self.root / "xcode.txt").write_text("Xcode 26.3\nBuild version 17C529\n")
        (self.root / "sdk-version.txt").write_text("26.2\n")
        (self.root / "sdk-build.txt").write_text("23C57\n")
        self.assertEqual(application(case, data)["status"], "build-failed")
        (self.root / "sdk-build.txt").write_text("wrong\n")
        with self.assertRaisesRegex(ValueError, "wrong SDK build"):
            application(case, data)
        case["triple"] = "x86_64-apple-ios26.2-simulator"
        self.assertEqual(application(case, data)["status"], "build-failed")
        (self.root / "sdk-build.txt").write_text("\n")
        with self.assertRaisesRegex(ValueError, "wrong SDK build"):
            application(case, data)
        del manifest["sdk-build.txt"]
        with self.assertRaisesRegex(ValueError, "missing application inputs"):
            application(case, data)

    def test_packaging_failure_retains_completed_products_without_claiming_build_rejection(self):
        self.application_input_files()
        case = {"host": "linux", "products": ["main.o", "executable", "payload.tar"],
                "triple": "arm64-apple-ios17.0"}
        data = {"root": self.root, "manifest": dict.fromkeys(
            ("tools.sha256", "sdk.nar", "linker.sha256", "main.o", "executable"), "hash"),
            "stage": "package", "exit": 1}
        with patch("verify.inspect_unsigned"):
            outcome = application(case, data)
        self.assertEqual(outcome["status"], "unavailable")
        self.assertEqual(outcome["sha256"], {"main.o": "hash", "executable": "hash", "payload.tar": None})

    def test_site_configuration_is_not_an_application_build(self):
        case = {"suite": "lit", "project": "lld"}
        data = {"root": self.root, "manifest": {}, "stage": "prepare-site", "exit": 1}
        self.assertEqual(regression(case, data),
                         {"status": "unavailable", "stage": "prepare-site", "exit": 1})

    def test_missing_regression_inputs_have_shared_outcome(self):
        common = {"lit.site.cfg.py", "CMakeCache.txt", "llvm-config.txt", "llvm-tools.json"}
        for roles, required in (
            ({}, common),
            ({"compiler": "llvm22-clang"}, common | {"clang-version.txt", "clang-resource-dir.txt"}),
            ({"linker": "llvm22-upstream"}, common | {"linker-version.txt"}),
            ({"compiler": "llvm22-clang", "linker": "llvm22-upstream"},
             common | {"clang-version.txt", "clang-resource-dir.txt", "linker-version.txt"}),
        ):
            for missing in required:
                for exit_code, status in ((0, "invalid"), (1, "unavailable")):
                    with self.subTest(roles=roles, missing=missing, exit=exit_code):
                        case = {"suite": "lit", **roles}
                        data = {"root": self.root, "manifest": dict.fromkeys(required - {missing}, "hash"),
                                "stage": "test" if exit_code else None, "exit": exit_code}
                        self.assertEqual(regression(case, data), {
                            "status": status, "exit": exit_code, "detail": "missing suite inputs"})

    def test_cross_version_lit_checks_selected_linker_not_test_release(self):
        case = {"suite": "lit", "project": "lld", "directory": "MachO",
                "source": {"release": "llvmorg-18.1.8"},
                "linker": "llvm22-upstream", "linkerDefinition": {"release": "22.1.8"},
                "tests": ["arch.s"]}
        for name in ("lit.site.cfg.py", "CMakeCache.txt"):
            (self.root / name).write_text("native evidence")
        packages = {"/nix/store/" + name: {"narHash": "sha256-" + "A" * 43 + "=", "narSize": 100}
                    for name in ("llvm", "llvm-dev", "lld")}
        (self.root / "llvm-tools.json").write_text(json.dumps(packages))
        (self.root / "llvm-config.txt").write_text("18.1.8\nAArch64 X86\nOFF\nRelease\nx86_64-linux-gnu\nYES\nshared\n")
        (self.root / "discovered.txt").write_text("-- Available Tests --\n  lld :: MachO/arch.s\n")
        (self.root / "lit.json").write_text(json.dumps({"tests": [
            {"name": "lld :: MachO/arch.s", "code": "PASS"}]}))
        def check(version):
            (self.root / "linker-version.txt").write_text("LLD " + version + "\n")
            self.manifest()
            return regression(case, {"root": self.root, "manifest": verify_manifest(self.root),
                                     "stage": None, "exit": 0})
        self.assertEqual(check("22.1.8")["status"], "complete")
        (self.root / "llvm-tools.json").write_text("{}")
        with self.assertRaisesRegex(ValueError, "invalid native LLVM package inventory"):
            check("22.1.8")
        (self.root / "llvm-tools.json").write_text(json.dumps(packages))
        with self.assertRaisesRegex(ValueError, "wrong packaged LLD version"):
            check("18.1.8")
        with self.assertRaisesRegex(ValueError, "wrong packaged LLD version"):
            check("22.1.80")
        (self.root / "llvm-config.txt").write_text("22.1.8\nAArch64 X86\nOFF\nRelease\nx86_64-linux-gnu\nYES\nshared\n")
        with self.assertRaisesRegex(ValueError, "wrong packaged LLVM version"):
            check("22.1.8")

    def test_native_llvm_configuration_uses_the_same_validation(self):
        from verify import llvm_configuration
        config = self.root / "llvm-config.txt"
        valid = ["18.1.8", "AArch64 X86", "OFF", "Release", "x86_64-linux-gnu", "YES", "shared"]
        config.write_text("\n".join(valid) + "\n")
        self.assertEqual(llvm_configuration(self.root, "llvmorg-18.1.8"), valid)
        for index, value in ((2, "unknown"), (6, "unknown")):
            broken = valid.copy()
            broken[index] = value
            config.write_text("\n".join(broken) + "\n")
            with self.assertRaisesRegex(ValueError, "wrong packaged LLVM configuration"):
                llvm_configuration(self.root, "llvmorg-18.1.8")

    def test_native_filecheck_ignores_inherited_options(self):
        from verify import inspect_unsigned
        with patch.dict("os.environ", {"FILECHECK_OPTS": "--allow-empty"}), \
                patch("verify.subprocess.check_output", side_effect=["arm64\n", b"headers"]) as native, \
                patch("verify.subprocess.run") as run:
            inspect_unsigned(self.root / "executable", "arm64-apple-ios17.0")
        self.assertEqual(native.call_args.args[0],
                         ["llvm-objdump", "--macho", "--arch=all", "--private-headers",
                          str(self.root / "executable")])
        self.assertNotIn("FILECHECK_OPTS", run.call_args.kwargs["env"])
        self.assertIn("--implicit-check-not=LC_CODE_SIGNATURE", run.call_args.args[0])

    def test_native_lit_exit_and_result_consistency(self):
        case = {"suite": "lit", "project": "lld", "directory": "MachO",
                "source": {"release": "llvmorg-22.1.8"},
                "linker": "llvm22-upstream", "linkerDefinition": {"release": "22.1.8"}, "tests": ["arch.s"]}
        for name in ("lit.site.cfg.py", "CMakeCache.txt"):
            (self.root / name).write_text("native evidence")
        packages = {"/nix/store/" + name: {"narHash": "sha256-" + "A" * 43 + "=", "narSize": 100}
                    for name in ("llvm", "llvm-dev", "lld")}
        (self.root / "llvm-tools.json").write_text(json.dumps(packages))
        (self.root / "llvm-config.txt").write_text("22.1.8\nAArch64 X86\nOFF\nRelease\nx86_64-linux-gnu\nYES\nshared\n")
        (self.root / "linker-version.txt").write_text("LLD 22.1.8")
        inventory = self.root / "discovered.txt"
        inventory.write_text("-- Available Tests --\n  lld :: MachO/arch.s\n")
        def check(code, exit, names=("lld :: MachO/arch.s",)):
            (self.root / "lit.json").write_text(json.dumps({"tests": [
                {"name": name, "code": code} for name in names]}))
            self.manifest()
            return regression(case, {"root": self.root, "manifest": verify_manifest(self.root),
                                     "stage": "test", "exit": exit})
        self.assertEqual(check("PASS", 0)["status"], "complete")
        case["tests"] = None
        self.assertEqual(check("PASS", 0)["status"], "complete")
        case["tests"] = ["arch.s"]
        inventory.unlink()
        with self.assertRaisesRegex(ValueError, "missing native discovery"):
            check("PASS", 0)
        inventory.write_text("-- Available Tests --\n  lld :: MachO/other.s\n")
        with self.assertRaisesRegex(ValueError, "native discovery disagrees"):
            check("PASS", 0)
        case["tests"] = None
        with self.assertRaisesRegex(ValueError, "incomplete or unexpected lit suite"):
            check("PASS", 0)
        case["tests"] = ["arch.s"]
        inventory.write_text("-- Available Tests --\n  lld :: MachO/arch.s\n")
        inventory.write_text("-- Available Tests --\n  lld :: MachO/arch.s\n  lld :: MachO/arch.s\n")
        with self.assertRaisesRegex(ValueError, "native discovery disagrees"):
            check("PASS", 0)
        case["tests"] = None
        with self.assertRaisesRegex(ValueError, "incomplete or unexpected lit suite"):
            check("PASS", 0)
        case["tests"] = ["arch.s"]
        inventory.write_text("-- Available Tests --\n  lld :: MachO/arch.s\n")
        with self.assertRaisesRegex(ValueError, "empty or duplicate native tests"):
            check("PASS", 0, ("lld :: MachO/arch.s",) * 2)
        for code in ("PASS", "XFAIL", "UNSUPPORTED", "FLAKYPASS", "FIXED"):
            self.assertEqual(check(code, 0)["status"], "complete")
            with self.assertRaisesRegex(ValueError, "lit exit disagrees"):
                check(code, 1)
        for code in ("FAIL", "XPASS", "UNRESOLVED", "TIMEOUT"):
            self.assertEqual(check(code, 1)["status"], "complete")
            with self.assertRaisesRegex(ValueError, "lit exit disagrees"):
                check(code, 0)
        for code in ("SKIPPED", "EXCLUDED"):
            self.assertEqual(check(code, 0)["status"], "unavailable")
            with self.assertRaisesRegex(ValueError, "lit exit disagrees"):
                check(code, 1)
        self.assertEqual(check("PASS", 2)["status"], "unavailable")
        with self.assertRaisesRegex(ValueError, "lit exit disagrees"):
            check("PASS", 137)
        with self.assertRaisesRegex(ValueError, "unknown native lit"):
            check("UNKNOWN", 0)

    def test_pinned_source_identity(self):
        pin = "sha256-" + "A" * 43 + "="
        definition = {"sourceKey": "upstream"}
        lock = {"root": "root", "nodes": {"root": {"inputs": {"upstream": "source"}},
                                          "source": {"locked": {"narHash": pin}}}}
        (self.root / "source.nar").write_text(pin + "\n")
        self.manifest()
        source_identity(self.root, verify_manifest(self.root), definition, lock)
        source_identity(self.root, verify_manifest(self.root), {}, lock)
        with self.assertRaisesRegex(ValueError, "missing upstream source NAR"):
            source_identity(self.root, {}, definition, lock)
        (self.root / "source.nar").write_text("sha256-" + "B" * 43 + "=\n")
        self.manifest()
        with self.assertRaises(ValueError):
            source_identity(self.root, verify_manifest(self.root), definition, lock)

if __name__ == "__main__":
    unittest.main()
