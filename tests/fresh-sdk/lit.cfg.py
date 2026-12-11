import os
import shlex
import lit.formats
config.name = "fresh prepared SDK execution: " + os.environ["SDK_TEST_FAMILY"]
config.test_format = lit.formats.ShTest(execute_external=True)
config.suffixes = [".test"]
config.test_source_root = os.path.dirname(__file__)
config.test_exec_root = os.environ["FRESH_LIT_ROOT"]
config.environment.update(os.environ)
config.substitutions.append(("%repo", shlex.quote(os.environ["GITHUB_WORKSPACE"])))
config.substitutions.append(("%executor", shlex.quote(os.environ["SDK_TEST_EXECUTOR"])))
