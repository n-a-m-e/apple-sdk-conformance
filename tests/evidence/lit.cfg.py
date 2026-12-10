import os
import lit.formats
config.name = "apple-sdk-conformance evidence replay"
config.test_format = lit.formats.ShTest(execute_external=True)
config.suffixes = [".test"]
config.test_source_root = os.path.dirname(__file__)
config.test_exec_root = os.environ["LIT_EXEC_ROOT"]
config.environment["PATH"] = os.environ["PATH"]
config.substitutions.append(("%evidence", os.environ["LIT_EVIDENCE"]))
