# Site adapter for independently packaged tools; upstream MachO/lit.local.cfg is unchanged.
import os
import sys
import re
import subprocess
import lit.formats
config.name = "LLVM upstream Mach-O regression"
config.test_format = lit.formats.ShTest(execute_external=False)
config.suffixes = [".s", ".yaml", ".ll", ".test", ".objtxt"]
config.excludes = ["Inputs"]
config.test_source_root = os.path.dirname(__file__)
config.test_exec_root = os.environ["UPSTREAM_LIT_EXEC"]
config.environment["PATH"] = os.environ["PATH"]
# lit may construct a restricted environment; explicitly forward only the
# already validated and cleared runtime controls from the resolved plan.
config.environment.update({k: v for k, v in os.environ.items() if k.startswith("CG_")})
# Discover assembler backends; an x86 Linux host can assemble ARM64 objects.
targets = subprocess.check_output(["llvm-mc", "--version"], text=True)
for feature, backend in (("x86", "x86"), ("aarch64", "aarch64")):
    if re.search(r"(?m)^\s*" + backend + r"\s+-", targets):
        config.available_features.add(feature)
config.available_features.add("system-linux")
