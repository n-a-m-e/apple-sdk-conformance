"""Declare MiniDarwin's documented runtime-provided binder, diagnostic only.

Source: microlift/minidarwin @ 53f1e23cd4ab3a49d926e3dd9a06f7e66b4385af
pkgs/rootfs.nix: runtimeProvided = [ "dyld_stub_binder" ];
No application import list or Apple export table is used as input.
"""
import pathlib
import re
import sys

src, dst, target = sys.argv[1:]
platform = {"x86_64-apple-macos10.13": "x86_64-macos",
            "arm64-apple-ios11.0": "arm64-ios",
            "arm64-apple-ios17.0": "arm64-ios",
            "x86_64-apple-ios17.0-simulator": "x86_64-ios-simulator"}[target]
text = pathlib.Path(src).read_text()
assert "dyld_stub_binder" not in text
docs = re.split(r"(?m)(?=^---(?:[ \t]|$))", text)
roots = [i for i, doc in enumerate(docs)
         if re.search(r"""(?m)^install-name:[ \t]*['"]?/usr/lib/libSystem\.B\.dylib['"]?[ \t]*$""", doc)]
assert len(roots) == 1, roots
i = roots[0]
doc = docs[i]
assert re.search(r"(?m)^tbd-version:\s*4\s*$", doc)
entry = f"  - targets: [ {platform} ]\n    symbols: [ dyld_stub_binder ]\n"
if re.search(r"(?m)^exports:\s*$", doc):
    doc = re.sub(r"(?m)^exports:[ \t]*\n", lambda m: m.group(0)+entry, doc, count=1)
else:
    assert re.search(r"(?m)^\.\.\.[ \t]*$", doc)
    doc = re.sub(r"(?m)^\.\.\.[ \t]*$", lambda m: "exports:\n"+entry+m.group(0), doc, count=1)
docs[i] = doc
pathlib.Path(dst).write_text("".join(docs))
