# Preserve Zig's original exports and architectures; only retarget target lists.
import pathlib
import re
import sys

p = pathlib.Path(sys.argv[1])
text = p.read_text()
def retarget(m):
    targets = [t.strip() for t in m.group(2).split(",") if t.strip()]
    replacements = {"arm64-macos": "arm64-ios", "x86_64-macos": "x86_64-ios-simulator"}
    targets = list(dict.fromkeys(replacements.get(t, t) for t in targets))
    return m.group(1) + "[ " + ", ".join(targets) + " ]"
text, n = re.subn(r"(\btargets:[ \t]*)\[([^\]]+)\]", retarget, text)
assert n > 0
p.write_text(text)
