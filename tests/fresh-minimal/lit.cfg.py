import os
import shlex
import lit.formats
config.name = "fresh minimal upstream application execution"
config.test_format = lit.formats.ShTest(execute_external=True)
config.suffixes = [".test"]
config.test_source_root = os.path.dirname(__file__)
config.test_exec_root = os.environ["FRESH_LIT_ROOT"]
# Preserve exactly the pinned toolchain and SDK environment prepared by the job.
config.environment.update(os.environ)
config.substitutions.append(("%repo", shlex.quote(os.environ["GITHUB_WORKSPACE"])))
