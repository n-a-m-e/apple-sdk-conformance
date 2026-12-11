"""Exercise complete, missing, misplaced, duplicate and diagnostic-status rows."""
import importlib.util
import tempfile
import unittest
from pathlib import Path

spec=importlib.util.spec_from_file_location("coverage",Path(__file__).resolve().parents[2]/"scripts/check-shard-coverage.py")
coverage=importlib.util.module_from_spec(spec)
spec.loader.exec_module(coverage)

def shard(number,sdk):
    return {"shard":number,"count":2,"matrix":{"include":[{"sdk":sdk,"target":"t","mode":"headers","replica":r} for r in (1,2)]}}

class CoverageTests(unittest.TestCase):
    def test_research(self):
        plan=[shard(0,"a"),shard(1,"b")]
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            def write(n,rows):
                d=root/f"pilot-research-component-comparison-{n}"
                d.mkdir(exist_ok=True)
                (d/"report.tsv").write_text("sdk\ttarget\tmode\treplica1\n"+rows)
            write(0,"a\tt\theaders\tmissing\n")
            write(1,"b\tt\theaders\tpassed\n")
            self.assertTrue(coverage.reconcile("research",plan,root,"pilot-")["coverageComplete"])
            write(0,"")
            self.assertEqual(coverage.reconcile("research",plan,root,"pilot-")["shards"][0]["missing"],[("a","t","headers")])
            write(0,"b\tt\theaders\tpassed\n")
            self.assertFalse(coverage.reconcile("research",plan,root,"pilot-")["coverageComplete"])
            write(0,"a\tt\theaders\tpassed\na\tt\theaders\tpassed\n")
            self.assertTrue(coverage.reconcile("research",plan,root,"pilot-")["shards"][0]["duplicates"])
    def test_retarget(self):
        self.assertEqual(len(coverage.expected_rows("retarget",shard(0,"minidarwin"))),7)
        self.assertEqual(len(coverage.expected_rows("retarget",shard(0,"osxcross-open"))),8)
        self.assertEqual(len(coverage.expected_rows("retarget",shard(0,"scalino"))),5)
    def test_replica_pair(self):
        s=shard(0,"a");s["matrix"]["include"].pop();s["count"]=1
        with self.assertRaises(ValueError):
            coverage.expected_rows("research",s)

if __name__=="__main__":
    unittest.main()
