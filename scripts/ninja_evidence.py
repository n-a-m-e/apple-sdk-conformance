"""Read native CMake File API and Ninja completion evidence."""
import json
from pathlib import Path
import re


def executable_paths(reply, directories):
    def read(name):
        if not re.fullmatch(r"[A-Za-z0-9_.+-]+[.]json", name):
            raise ValueError("unsafe CMake reply filename")
        return json.loads((reply / name).read_text())

    indexes = sorted(reply.glob("index-*.json"))
    if len(indexes) != 1:
        raise ValueError("expected one fresh CMake reply index")
    index = read(indexes[0].name)
    model = read(index["reply"]["codemodel-v2"]["jsonFile"])
    if model["kind"] != "codemodel" or model["version"]["major"] != 2:
        raise ValueError("wrong CMake codemodel version")
    config, = model["configurations"]
    paths = []
    for entry in config["targets"]:
        target = read(entry["jsonFile"])
        if target["id"] != entry["id"]:
            raise ValueError("wrong CMake target identity")
        if target["type"] != "EXECUTABLE":
            continue
        # The plan selects source directories, not executable destinations.
        source = target["paths"]["source"]
        if not any(source == d or source.startswith(d + "/") for d in directories):
            continue
        primary = [a["path"] for a in target["artifacts"]
                   if Path(a["path"]).name == target["nameOnDisk"]]
        if len(primary) != 1:
            raise ValueError("ambiguous CMake primary executable")
        paths.append(primary[0])
    if not paths or len(paths) != len(set(paths)) or not all(
        re.fullmatch(r"([A-Za-z0-9_+.-]+/)*[A-Za-z0-9_+.-]+", p)
        and not {".", ".."} & set(p.split("/")) for p in paths
    ):
        raise ValueError("invalid CMake executable inventory")
    return sorted(paths)


def completed_paths(log):
    if not log.is_file():
        return set()
    return {fields[3] for line in log.read_text().splitlines()[1:]
            if len(fields := line.split("\t")) == 5}
