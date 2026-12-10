"""Change only libSystem's own umbrella version declarations, preserving child documents.
No exports, re-exports, platform declarations or executable bytes are changed.
"""
import pathlib
import re
import sys

src, dst, current, compat = sys.argv[1:]
for v in (current, compat):
    if not re.fullmatch(r"\d+\.\d+\.\d+", v):
        raise ValueError(f"invalid version {v!r}")
text = pathlib.Path(src).read_text()
docs = re.split(r"(?m)(?=^---(?:[ \t]|$))", text)
root = [i for i, doc in enumerate(docs)
        if re.search(r"""(?m)^install-name:[ \t]*['"]?/usr/lib/libSystem\.B\.dylib['"]?[ \t]*$""", doc)]
if len(root) != 1:
    raise ValueError(f"expected one libSystem umbrella, found {len(root)}")
i = root[0]
doc = docs[i]
for field, value in (("current-version", current), ("compatibility-version", compat)):
    pattern = rf"(?m)^{field}:[^\n]*\n?"
    if len(re.findall(pattern, doc)) > 1:
        raise ValueError(f"duplicate {field}")
    doc = re.sub(pattern, "", doc)
    doc, count = re.subn(r"(?m)^install-name:[^\n]*$", lambda m: m.group(0) + f"\n{field}: {value}", doc, count=1)
    if count != 1:
        raise ValueError("missing install-name")
docs[i] = doc
pathlib.Path(dst).write_text("".join(docs))
