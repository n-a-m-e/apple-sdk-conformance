"""Canonical packaging of pinned upstream fixture data; no copied executable."""
import hashlib
import json
import pathlib
import plistlib
import shutil
import sys

definition, source, bundle, manifest = map(pathlib.Path, sys.argv[1:])
app = json.loads(definition.read_text())["appDefinition"]
leaf = app["leaf"]

def safe_path(root, name):
    relative = pathlib.PurePosixPath(name)
    if relative.is_absolute() or ".." in relative.parts or not relative.parts:
        raise ValueError(f"unsafe fixture path: {name}")
    path = root.joinpath(*relative.parts)
    if not path.resolve().is_relative_to(root.resolve()):
        raise ValueError(f"fixture escapes root: {name}")
    return path

bundle.mkdir(parents=True, exist_ok=True)
plist = safe_path(source, app["plist"]).read_bytes()
if app.get("template", False):
    for old, new in {
        b"$(PRODUCT_NAME)": leaf.encode(),
        b"$(PRODUCT_BUNDLE_IDENTIFIER)": ("org.example." + leaf).encode(),
        b"$(PRODUCT_BUNDLE_PACKAGE_TYPE)": b"AAPL",
    }.items():
        plist = plist.replace(old, new)
    fields = plistlib.loads(plist)
    fields["CFBundleExecutable"] = leaf
    plist = plistlib.dumps(fields)
(bundle / "Info.plist").write_bytes(plist)
files = {"Info.plist": hashlib.sha256(plist).hexdigest()}
for resource in app.get("resources", []):
    name = resource["destination"]
    if name in files or name == leaf:
        raise ValueError(f"duplicate fixture destination: {name}")
    dest = safe_path(bundle, name)
    dest.parent.mkdir(parents=True, exist_ok=True)
    data = safe_path(source, resource["source"]).read_bytes()
    dest.write_bytes(data)
    files[name] = hashlib.sha256(data).hexdigest()
for name in files:
    (bundle / name).chmod(0o644)
manifest.write_text(json.dumps(files, sort_keys=True) + "\n")
