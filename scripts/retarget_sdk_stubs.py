"""Retarget only explicit upstream TBD platform declarations, not ABI content."""
from pathlib import Path
import re
import sys

TARGETS = {"arm64-macos": "arm64-ios", "x86_64-macos": "x86_64-ios-simulator"}
# Match the simple, unquoted YAML flow lists used by the selected sources.
# Do not modify symbol lists, comments, install names or unsupported formats.
LIST = re.compile(
    r"^([ \t]*(?:-[ \t]+)?targets:[ \t]*\[)"
    r"(\s*[A-Za-z0-9_-]+(?:\s*,\s*[A-Za-z0-9_-]+)*\s*,?\s*)(\])",
    re.MULTILINE,
)
TOKEN = re.compile(r"[A-Za-z0-9_-]+")
LEGACY = re.compile(r"^([ \t]*platform:[ \t]*)macosx?([ \t]*(?:#.*)?)(?=\r?$)", re.MULTILINE)


def retarget(text):
    def change(match):
        original = TOKEN.findall(match[2])
        mapped = [TARGETS.get(t, t) for t in original]
        if original == mapped:
            return match[0]
        if len(set(mapped)) != len(mapped):
            body = " " + ", ".join(dict.fromkeys(mapped)) + " "
        else:
            body = TOKEN.sub(lambda t: TARGETS.get(t[0], t[0]), match[2])
        return match[1] + body + match[3]

    return LEGACY.sub(r"\g<1>ios\2", LIST.sub(change, text))


def retarget_tree(root):
    if not root.is_dir() or root.is_symlink():
        raise ValueError("expected real stub directory")
    for path in sorted(root.rglob("*.tbd")):
        if not path.is_file() or path.is_symlink():
            continue
        original = path.read_bytes()
        updated = retarget(original.decode("utf-8")).encode("utf-8")
        if updated != original:
            path.write_bytes(updated)


if __name__ == "__main__":
    retarget_tree(Path(sys.argv[1]))
