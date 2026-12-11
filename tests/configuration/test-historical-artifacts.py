"""Synthetic paginated inventory and ZIP transport tests, no live API."""
import copy
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

spec = importlib.util.spec_from_file_location("historical", "scripts/historical-artifacts.py")
h = importlib.util.module_from_spec(spec)
spec.loader.exec_module(h)


class TestHistoricalArtifacts(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.pin = "a"*40
        self.env = patch.dict(os.environ, GITHUB_REPOSITORY="fixture/repo",
                              GITHUB_RUN_ID="123", GITHUB_SHA="b"*40)
        self.env.start()
        self.addCleanup(self.env.stop)
        self.archive = self.root/"fixture.zip"
        with zipfile.ZipFile(self.archive, "w") as z:
            z.writestr("payload.tar", b"original bytes")
        self.data = self.archive.read_bytes()
        self.manifest = dict(schemaVersion=1, repository="fixture/repo", consumerRun="123",
                             consumerCommit="b"*40, sources=[dict(id=7, head_repository=dict(full_name="fixture/repo"),
                             head_branch="main", head_sha=self.pin, status="completed")])
        self.artifacts = [dict(id=aid, name=name, expired=False,
                               digest="sha256:"+hashlib.sha256(self.data).hexdigest(),
                               size_in_bytes=len(self.data),
                               workflow_run=dict(id=7,head_sha=self.pin,head_branch="main"))
                          for aid,name in [(10,"fixture-a"),(11,"fixture-b")]]
        self.req = lambda mode, selector: dict(run="7",commit=self.pin,mode=mode,selector=selector)

    def resolved(self, requests=None):
        requests = requests or [self.req("name","fixture-a"),self.req("pattern","fixture-*"),
                                self.req("pattern","fixture-a")]
        calls = []
        def list_inventory(repo, run, row):
            calls.append(run)
            return self.artifacts
        out = h.resolve(copy.deepcopy(self.manifest),requests,list_inventory)
        self.assertEqual(calls,["7"])
        return out

    def fake_download(self, args, stdout, check):
        self.assertEqual(args[:2],["gh","api"])
        self.assertRegex(args[2],r"^repos/fixture/repo/actions/artifacts/(10|11)/zip$")
        stdout.write(self.data)

    def test_dedup_and_layout(self):
        m = self.resolved()
        self.assertEqual(m["uniqueArtifactCount"],2)
        self.assertEqual(m["uniqueSelectorCount"],3)
        with patch.object(subprocess,"run",side_effect=self.fake_download) as api:
            h.download(m,"7",self.pin,"name","fixture-a",self.root/"exact")
            h.download(m,"7",self.pin,"pattern","fixture-*",self.root/"pattern")
            h.download(m,"7",self.pin,"pattern","fixture-a",self.root/"one")
        self.assertEqual(api.call_count,4)
        for path in ("exact/payload.tar","pattern/fixture-a/payload.tar","pattern/fixture-b/payload.tar","one/fixture-a/payload.tar"):
            self.assertEqual((self.root/path).read_bytes(),b"original bytes")

    def test_reject_missing_expired_ambiguous_and_digestless(self):
        with self.assertRaises(ValueError):
            self.resolved([self.req("name","absent")])
        self.artifacts[0]["expired"]=True
        with self.assertRaises(ValueError):
            self.resolved([self.req("name","fixture-a")])
        self.artifacts[0]["expired"]=False
        self.artifacts[0]["digest"]=None
        with self.assertRaises(ValueError):
            self.resolved()
        self.artifacts[0]["digest"]=self.artifacts[1]["digest"]
        self.artifacts[1]["name"]="fixture-a"
        with self.assertRaises(ValueError):
            self.resolved([self.req("name","fixture-a")])

    def test_reject_invalid_context_or_unplanned_selector(self):
        m = self.resolved()
        with patch.object(subprocess,"run") as api:
            for args in [("7",self.pin,"name","fixture-b"),("8",self.pin,"name","fixture-a"),
                         ("7","c"*40,"name","fixture-a")]:
                with self.assertRaises(ValueError):
                    h.download(m,*args,self.root/"bad")
            m["consumerCommit"]="c"*40
            with self.assertRaises(ValueError):
                h.download(m,"7",self.pin,"name","fixture-a",self.root/"bad")
            api.assert_not_called()

    def test_digest_mismatch_no_extraction(self):
        m = self.resolved()
        self.data += b"tampered"
        with patch.object(subprocess,"run",side_effect=self.fake_download):
            with self.assertRaises(ValueError):
                h.download(m,"7",self.pin,"name","fixture-a",self.root/"bad")
        self.assertFalse((self.root/"bad").exists())

    def test_paginated_inventory(self):
        pages = [{"total_count":2,"artifacts":[a]} for a in self.artifacts]
        with patch.object(subprocess,"check_output",return_value=json.dumps(pages).encode()) as api:
            self.assertEqual(h.inventory("fixture/repo","7",self.manifest["sources"][0]),self.artifacts)
            api.assert_called_once()
        pages[0]["total_count"]=3
        with patch.object(subprocess,"check_output",return_value=json.dumps(pages).encode()):
            with self.assertRaises(ValueError):
                h.inventory("fixture/repo","7",self.manifest["sources"][0])

    def test_frozen_selection_and_cache(self):
        import datetime
        req = self.req("name","fixture-a")
        a = dict(self.artifacts[0], expires_at=(datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(days=1)).isoformat())
        entry = dict(source=self.manifest["sources"][0], selections={"name:fixture-a":[10]}, artifacts={"10":a})
        path = self.root/"catalog.json"
        path.write_text(json.dumps(dict(schemaVersion=1,repository="fixture/repo",runs={"7":entry})))
        with patch.dict(os.environ,FROZEN_SOURCE_CATALOG=str(path)):
            with patch.object(h,"inventory") as api:
                m = h.resolve(copy.deepcopy(self.manifest),[req],api)
                api.assert_not_called()
            self.assertEqual(m["inventoryRunCount"],0)
            self.assertEqual(m["frozenInventoryRunCount"],1)
            self.assertEqual(h.frozen_sources([req]),{"7":entry})
            self.assertEqual(h.frozen_sources([req,self.req("name","fixture-b")]),{})
            self.assertEqual(h.frozen_sources([dict(req,allowInProgress=True)]),{})
            a["expires_at"]="2000-01-01T00:00:00Z"
            path.write_text(json.dumps(dict(schemaVersion=1,repository="fixture/repo",runs={"7":entry})))
            with self.assertRaises(ValueError):
                h.resolve(copy.deepcopy(self.manifest),[req])

    def test_central_plan_subset(self):
        m = self.resolved()
        m["apiBudget"]={"admitted":True}
        h.validate_plan(m,[self.req("name","fixture-a")])
        with self.assertRaises(ValueError):
            h.validate_plan(m,[self.req("name","fixture-b")])
        with self.assertRaises(ValueError):
            h.validate_plan(m,[dict(self.req("name","fixture-a"),commit="c"*40)])
        m["apiBudget"]["admitted"]=False
        with self.assertRaises(ValueError):
            h.validate_plan(m,[self.req("name","fixture-a")])

    def test_shared_zip_bundle_and_worker(self):
        m = self.resolved()
        requests=[self.req("name","fixture-a"),self.req("pattern","fixture-*"),self.req("pattern","fixture-a")]
        m["sharedZipPlan"]=h.shared_zip_plan(m,requests,len(self.data))
        self.assertEqual(m["sharedZipPlan"]["ids"],[10])
        self.assertEqual(m["sharedZipPlan"]["estimatedAvoidedHistoricalDownloads"],2)
        cache=self.root/"cache"
        with patch.object(subprocess,"run",side_effect=self.fake_download) as api:
            h.bundle_shared(m,cache)
            self.assertEqual(api.call_count,1)
            with patch.dict(os.environ,SHARED_HISTORICAL_ZIP_CACHE=str(cache)):
                h.download(m,"7",self.pin,"name","fixture-a",self.root/"one")
                h.download(m,"7",self.pin,"pattern","fixture-a",self.root/"two")
                self.assertEqual(api.call_count,1)
                (cache/"10.zip").write_bytes(b"bad")
                with self.assertRaises(ValueError):
                    h.download(m,"7",self.pin,"name","fixture-a",self.root/"bad")
                self.assertEqual(api.call_count,1)
        with patch.dict(os.environ,SHARED_HISTORICAL_ZIP_CACHE=""):
            with self.assertRaises(ValueError):
                h.download(m,"7",self.pin,"name","fixture-a",self.root/"missing")
        self.assertEqual(h.shared_zip_plan(m,requests,1)["ids"],[])

    def test_partition_shared(self):
        m = self.resolved()
        m["apiBudget"] = {"admitted": True}
        req = self.req("name","fixture-a")
        other = self.req("pattern","fixture-*")
        m["sharedZipPlan"] = h.shared_zip_plan(m,[req,req,other,other],2*len(self.data))
        cache = self.root/"shared"
        plans = self.root/"plans"
        plans.mkdir()
        for family, requests in (("relink",[req]),("byte",[req]),("payload",[other]),("modern",[self.req("pattern","fixture-a")])):
            (plans/f"{family}.json").write_text(json.dumps(requests))
        with patch.object(subprocess,"run",side_effect=self.fake_download) as api:
            h.bundle_shared(m,cache)
            result = h.partition_shared(m,cache,plans,self.root/"families")
            self.assertEqual(api.call_count,2)
        self.assertEqual(result["relink"]["ids"],[10])
        self.assertEqual(result["payload"]["ids"],[10,11])
        self.assertEqual(result["modern"]["bytesAvoidedPerRestore"],len(self.data))
        self.assertFalse((self.root/"families"/"relink"/"11.zip").exists())
        self.assertEqual((self.root/"families"/"payload"/"11.zip").read_bytes(),self.data)
        (cache/"10.zip").write_bytes(b"bad")
        with self.assertRaises(ValueError):
            h.partition_shared(m,cache,plans,self.root/"bad-families")

    def test_api_budget(self):
        m = self.resolved()
        m["uniqueRunCount"]=1
        requests=[self.req("name","fixture-a"),self.req("pattern","fixture-*"),
                  self.req("name","fixture-a")]
        rate=lambda remaining: {"resources":{"core":{"remaining":remaining,"limit":1000,"reset":123456}}}
        low=h.budget_plan(m,requests,rate(103),100)
        self.assertEqual(low["plannedHistoricalZipRequests"],4)
        self.assertEqual(low["minimumRequired"],104)
        self.assertFalse(low["admitted"])
        self.assertTrue(h.budget_plan(m,requests,rate(104),100)["admitted"])
        shared = dict(m, sharedZipPlan=h.shared_zip_plan(m, requests, len(self.data)))
        admitted = h.budget_plan(shared,requests,rate(103),100)
        self.assertEqual(admitted["logicalHistoricalZipRequests"],4)
        self.assertEqual(admitted["plannedHistoricalZipRequests"],2)
        self.assertTrue(admitted["admitted"])
        with self.assertRaises(ValueError):
            h.budget_plan(m,requests,rate(1001),100)
        with patch.dict(os.environ,HISTORICAL_API_BUDGET_RESERVE="100"):
            with patch.object(subprocess,"check_output",return_value=json.dumps(rate(1)).encode()) as api:
                with self.assertRaises(ValueError):
                    h.apply_budget(m,requests)
                api.assert_called_once_with(["gh","api","rate_limit"])

    def test_zip_traversal_and_symlink(self):
        with zipfile.ZipFile(self.archive,"w") as z:
            z.writestr("../escape",b"bad")
        with self.assertRaises(ValueError):
            h.extract(self.archive,self.root/"extract")
        self.assertFalse((self.root/"escape").exists())
        with zipfile.ZipFile(self.archive,"w") as z:
            item=zipfile.ZipInfo("link")
            item.create_system=3
            item.external_attr=0o120777<<16
            z.writestr(item,"../escape")
        with self.assertRaises(ValueError):
            h.extract(self.archive,self.root/"extract")


if __name__=="__main__":
    unittest.main()
