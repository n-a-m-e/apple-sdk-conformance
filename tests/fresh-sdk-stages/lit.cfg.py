import os
from pathlib import Path
import shlex
import lit.formats

config.name = "Handmade C fresh stage evidence"
config.test_format = lit.formats.ShTest(execute_external=True)
config.suffixes = [".test"]
config.test_source_root = os.path.dirname(__file__)
config.test_exec_root = os.environ["FRESH_STAGE_ROOT"]
config.environment.update(os.environ)
evidence = Path(os.environ["FRESH_STAGE_EVIDENCE"])
config.substitutions.append(("%evidence", shlex.quote(str(evidence))))
config.substitutions.append(("%repo", shlex.quote(os.environ["GITHUB_WORKSPACE"])))
def success(stage):
    p = evidence / (stage + ".exit")
    return p.is_file() and p.read_text().strip() == "0"
if success("compile"):
    config.available_features.add("compiled")
if success("link"):
    config.available_features.add("linked")
if os.environ["SCOPE"] != "compile-only":
    config.available_features.add("link-required")
