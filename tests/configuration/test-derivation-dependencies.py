"""Synthetic graph fixtures, not build evidence."""
import importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location("deps", Path("scripts/report-derivation-dependencies.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
old = {"root1":{"inputDrvs":{"dep1":[]}},"dep1":{"inputDrvs":{}},"unrelated":{"inputDrvs":{}}}
new = {"root2":{"inputDrvs":{"dep2":[]}},"dep2":{"inputDrvs":{}},"unrelated":{"inputDrvs":{}}}
inventory = lambda root, dep: [{"attr":"host.classic","drvPath":root},{"attr":"host.tapi","drvPath":dep},{"attr":"host.current","drvPath":"unrelated"}]
consumers = [{"root":"host.classic","family":"clean-link","scope":"classic"},{"root":"host.current","family":"current-cctools","scope":"diagnostic"}]
report = module.select(consumers, inventory("root1","dep1"), inventory("root2","dep2"), old, new)
assert report["complete"] and report["retainExistingSelection"]
assert report["consumers"][0]["affected"] and report["consumers"][0]["changedRegisteredInputs"] == ["host.classic","host.tapi"]
assert not report["consumers"][1]["affected"]
try:
    module.closure({"root":{"inputDrvs":{"absent":[]}}}, "root")
except ValueError:
    pass
else:
    raise AssertionError("Missing transitive input accepted")
