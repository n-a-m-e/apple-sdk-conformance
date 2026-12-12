"""C-Reduce predicate: successful links with a selected reproducible difference."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

def measure():
    cfg = json.loads(Path(os.environ["REDUCTION_CONFIG"]).read_text())
    work = Path("work")
    work.mkdir(exist_ok=True)
    for path in work.iterdir():
        path.unlink()
    cc = cfg["compilerPath"]
    profile = cfg["profile"]
    triple = profile["targets"]["simulator"]
    subprocess.run([cc, "-target", triple, "-isysroot", cfg["compiled"], *profile["flags"], *profile["metadataFlags"],
                    "-Werror=implicit-function-declaration", "-c", "fixture.c", "-o", "work/main.o"],
                   check=True, timeout=30)
    observations = {}
    for side in ("control", "candidate"):
        env = {k: v for k, v in os.environ.items()
               if not k.startswith("CG_") and k not in ("RC_UUID_SALT", "LD_FORCE_LEGACY_VERSION_LOAD_CMDS")}
        env.update(cfg[side]["definition"]["runtime"])
        target = work / side
        subprocess.run([cfg[side]["path"], "-arch", "x86_64", "-platform_version", "ios-simulator",
                        profile["deploymentVersion"], profile["sdkVersion"], "-no_adhoc_codesign",
                        "-fixup_chains", "-syslibroot", cfg["linked"], "work/main.o", "-lSystem",
                        "-o", str(target)], env=env, check=True, timeout=30)
        headers = subprocess.check_output([cfg["objdump"], "--macho", "--private-headers", str(target)],
                                          text=True, timeout=10)
        (work / (side + ".txt")).write_text(headers)
        prop = cfg["property"]
        if prop == "bytes":
            observations[side] = target.read_bytes()
        else:
            command = "LC_UUID" if prop == "uuid" else "LC_BUILD_VERSION"
            blocks = re.split(r"(?m)^Load command \d+\s*$", headers)
            matches = [block.strip() for block in blocks if re.search(r"(?m)^\s*cmd\s+" + command + r"\s*$", block)]
            if len(matches) != 1:
                raise ValueError("selected load command not present exactly once")
            observations[side] = matches[0]
    return observations["control"] != observations["candidate"]

if __name__ == "__main__":
    try:
        sys.exit(0 if measure() else 1)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        print("unusable measurement:", exc, file=sys.stderr)
        sys.exit(2)
