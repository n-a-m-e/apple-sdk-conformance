# Standalone bounded pilot: upstream MachO/lit.local.cfg is unchanged.
import os
import sys
import lit.formats
config.name = "LLVM upstream Mach-O regression"
config.test_format = lit.formats.ShTest(execute_external=False)
config.suffixes = [".s"]
config.test_source_root = os.path.dirname(__file__)
config.test_exec_root = os.environ["UPSTREAM_LIT_EXEC"]
config.environment["PATH"] = os.environ["PATH"]
config.available_features.update(["x86","system-linux"])
