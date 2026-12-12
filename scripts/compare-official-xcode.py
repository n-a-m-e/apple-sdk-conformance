"""Verify independent native builds with the common evidence integrity reader."""
import os
from pathlib import Path
import subprocess

from evidence import read_json, require, verify_manifest

reference = os.environ["REFERENCE"]
identity = {k: os.environ[v] for k, v in (("commit", "GITHUB_SHA"), ("run", "GITHUB_RUN_ID"), ("attempt", "GITHUB_RUN_ATTEMPT"))}
roots = [Path("evidence") / f"official-{identity['attempt']}-{reference}-{r}" for r in (1, 2)]
required = {"identity.json", "build.exit", "declared-inputs.txt", "metadata-check.txt", "host-tools.txt", "source-identity.txt", "environment.txt", "payload.tar"}
ipa = {"padmint": "PadMint-ios-unsigned.ipa", "day-showcase": "Day-Showcase-ios-unsigned.ipa"}.get(reference)
if ipa:
    required.add(ipa)
for replica, root in enumerate(roots, 1):
    manifest = verify_manifest(root)
    require(required <= manifest.keys(), "missing native build evidence")
    require(read_json(root / "identity.json") == identity | {"reference": reference, "replica": str(replica)}, "wrong replica identity")
    require((root / "build.exit").read_text().strip() == "0", "unsuccessful build")
    require(all((root / name).stat().st_size > 0 for name in required), "empty required evidence")
fields = ["source-identity.txt", "declared-inputs.txt", "metadata-check.txt", "payload.tar"]
if ipa:
    fields.append(ipa)
# Different host records are observations, not a reason to modify the payload.
lines = [f"## {reference} — independent Xcode applications"]
equal = True
for name in fields + ["environment.txt"]:
    rc = subprocess.run(["cmp", "-s", *(str(root / name) for root in roots)]).returncode
    require(rc in (0, 1), "comparison failed")
    lines.append(f"- {name}: {'identical' if rc == 0 else 'different'}")
    if name != "environment.txt":
        equal &= rc == 0
with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
    summary.write("\n".join(lines) + "\n")
require(equal, "independent native payloads or declared inputs differ")
