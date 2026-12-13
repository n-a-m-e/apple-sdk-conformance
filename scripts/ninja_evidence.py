"""Interpret native CMake/Ninja evidence without a second inventory format."""
import re


def executable_paths(inventory, directories):
    # CMake emits the primary output before byproducts for each link rule.
    primary = {}
    for line in inventory.read_text().splitlines():
        path, _, rule = line.partition(": ")
        if re.fullmatch(r"[A-Za-z0-9_]+_EXECUTABLE_LINKER__\S+", rule):
            primary.setdefault(rule, path)
    paths = sorted(p for p in primary.values() if any(p.startswith(d + "/") for d in directories))
    if not paths or len(paths) != len(set(paths)) or not all(
        re.fullmatch(r"([A-Za-z0-9_+.-]+/)*[A-Za-z0-9_+.-]+", p)
        and not {".", ".."} & set(p.split("/")) for p in paths
    ):
        raise ValueError("invalid Ninja executable inventory")
    return paths


def completed_paths(log):
    if not log.is_file():
        return set()
    return {fields[3] for line in log.read_text().splitlines()[1:]
            if len(fields := line.split("\t")) == 5}
