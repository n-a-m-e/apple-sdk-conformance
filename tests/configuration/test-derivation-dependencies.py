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

# Both Nix JSON generations must produce identical normalized dependency edges.
v3 = {"/nix/store/root.drv":{"inputDrvs":{"/nix/store/dep.drv":["out"]}}, "/nix/store/dep.drv":{"inputDrvs":{}}}
v4 = {"version":4,"derivations":{"root.drv":{"inputs":{"drvs":{"dep.drv":["out"]}}}, "dep.drv":{"inputs":{"srcs":[]}}}}
assert module.normalize_graph(v3)==module.normalize_graph(v4)
assert module.closure(module.normalize_graph(v4),"/nix/store/root.drv")==set(v3)
for bad in ({"version":99,"derivations":{}},{"root.drv":{"inputs":{}}}):
    try:
        module.normalize_graph(bad)
    except ValueError:
        pass
    else:
        raise AssertionError("Unsupported graph accepted")
