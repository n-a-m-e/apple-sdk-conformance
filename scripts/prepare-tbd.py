"""Explicit public TBD input preparation; never consume Apple SDK or output bytes."""
from pathlib import Path
import re
import sys


def retarget(text):
    # Same platform-only substitutions as main's retarget-sdk-stubs.sh.
    def line(value):
        if "targets:" not in value and "platform:" not in value:
            return value
        value = value.replace("x86_64-macos", "x86_64-ios-simulator")
        value = value.replace("arm64-macos", "arm64-ios")
        return re.sub(r"platform:[ \t]*macosx?$", "platform: ios", value)
    return "".join(map(line, text.splitlines(keepends=True)))


def align(text, current, compat):
    # Recovered from main's align-libsystem-version.py. Only the umbrella
    # document changes; leave exports, reexports and child documents intact.
    if not all(re.fullmatch(r"\d+\.\d+\.\d+", v) for v in (current, compat)):
        raise ValueError("invalid declared libSystem version")
    docs = re.split(r"(?m)(?=^---(?:[ \t]|$))", text)
    root = [i for i, doc in enumerate(docs)
            if re.search(r"""(?m)^install-name:[ \t]*['"]?/usr/lib/libSystem\.B\.dylib['"]?[ \t]*$""", doc)]
    if len(root) != 1:
        raise ValueError(f"expected one libSystem umbrella, found {len(root)}")
    doc = docs[root[0]]
    for field, value in (("current-version", current), ("compatibility-version", compat)):
        pattern = rf"(?m)^{field}:[^\n]*\n?"
        if len(re.findall(pattern, doc)) > 1:
            raise ValueError(f"duplicate {field}")
        doc = re.sub(pattern, "", doc)
        doc, count = re.subn(r"(?m)^install-name:[^\n]*$", lambda m: m.group(0) + f"\n{field}: {value}", doc, count=1)
        if count != 1:
            raise ValueError("missing install-name")
    docs[root[0]] = doc
    return "".join(docs)


def prepare(root, versions=()):
    root = root.resolve(strict=True)
    stubs = sorted(p for p in root.rglob("*.tbd") if p.is_file() and not p.is_symlink()
                   and p.resolve().is_relative_to(root))
    if not stubs:
        raise ValueError("no public text stubs")
    for path in stubs:
        original = path.read_bytes().decode()
        updated = retarget(original)
        if updated != original:
            path.write_bytes(updated.encode())
    if versions:
        for name in ("libSystem.tbd", "libSystem.B.tbd"):
            path = root / name
            if path.is_file() and path.resolve().is_relative_to(root):
                text = path.read_bytes().decode()
                if "tbd-version:" in text:
                    path.write_bytes(align(text, *versions).encode())
                    break
        else:
            raise ValueError("missing public libSystem umbrella stub")


if __name__ == "__main__":
    if len(sys.argv) not in (2, 4):
        raise SystemExit("usage: prepare-tbd.py usr/lib [current compatibility]")
    prepare(Path(sys.argv[1]), sys.argv[2:])
