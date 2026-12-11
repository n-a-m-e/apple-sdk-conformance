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
# lit may construct a restricted environment; explicitly forward only the
# already validated and cleared runtime controls from the resolved plan.
config.environment.update({k: v for k, v in os.environ.items() if k.startswith("CG_")})
config.available_features.update(["x86","system-linux"])
