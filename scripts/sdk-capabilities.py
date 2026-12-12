"""Compile-only public SDK probes. Never execute target code or export Apple SDK contents."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

policy = json.loads(Path("tests/sdk-capabilities.json").read_text())
out = Path("capability-evidence")
out.mkdir(exist_ok=True)
cc, compiled, linked, triple = sys.argv[1:5]
sdk, target, stage, replica = (os.environ[k] for k in ("SDK_ID", "SDK_TARGET", "SDK_STAGE", "REPLICA"))
identity = {k: os.environ[v] for k, v in (("commit","GITHUB_SHA"), ("run","GITHUB_RUN_ID"), ("attempt","GITHUB_RUN_ATTEMPT"))}
identity.update(sdk=sdk, target=target, stage=stage, replica=int(replica), triple=triple)
results = {"identity": identity, "policyHash": hashlib.sha256(Path("tests/sdk-capabilities.json").read_bytes()).hexdigest(), "probes": {}}
base = [cc, "-target", triple, "-isysroot", compiled, "-std=c11", "-D_DARWIN_C_SOURCE", "-Werror=implicit-function-declaration", "-Werror=incompatible-pointer-types"]

def invoke(name, args, source=None):
    process = subprocess.run(args, input=source, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=90)
    if sdk != "apple":
        (out / (name + ".log")).write_text(process.stderr)
    return process

for name, probe in policy["probes"].items():
    headers = "".join(f"#include <{header}>\n" for header in probe["headers"])
    declaration = headers + "void probe(void) {" + ";".join(probe["declarations"]) + ";}\n"
    header = invoke(name + "-headers", base + ["-x", "c", "-fsyntax-only", "-"], headers)
    api = invoke(name + "-api", base + ["-x", "c", "-fsyntax-only", "-"], declaration)
    # The generated globals encode only declared numeric ABI facts; no SDK header text is exported.
    source = headers + "".join(f"const long long probe_{key} = (long long)({expr});\n" for key, expr in probe["abi"].items())
    ir = invoke(name + "-abi", base + ["-x", "c", "-S", "-emit-llvm", "-o", "-", "-"], source)
    values = dict(re.findall(r"^@probe_([a-zA-Z0-9_]+) = .*?constant i64 (-?\d+)\b", ir.stdout, re.M))
    valid = ir.returncode == 0 and set(values) == set(probe["abi"])
    results["probes"][name] = {"headers": header.returncode == 0, "api": api.returncode == 0,
                               "abi": {k: int(v) for k, v in values.items()} if valid else None}
# Link the declared public symbols with a single fixed source. This is not a runtime test.
src = "extern long write(int,const void*,unsigned long); extern long read(int,void*,unsigned long); extern int close(int); extern void _exit(int); int main(void){char c=0; read(0,&c,1);write(1,&c,1);close(0);_exit(0);return 0;}"
linker = os.environ.get("PROBE_LD")
cmd = [cc, "-target", triple, "-isysroot", linked, "-x", "c", "-", "-o", str(out / "probe-executable"), "-Wl,-no_adhoc_codesign", "-nostdlib", "-fno-stack-protector", "-Wl,-lSystem"]
if linker:
    cmd.append("--ld-path=" + linker)
link = invoke("symbols", cmd, src)
results["symbolLink"] = link.returncode == 0
if (out / "probe-executable").exists():
    (out / "probe-executable").unlink()
tapi = os.environ.get("PROBE_TAPI")
stub = next((Path(linked) / p for p in policy["stubPaths"] if (Path(linked) / p).is_file()), None)
if stub is not None and tapi:
    architecture = triple.split("-")[0]
    parsed = invoke("tapi", [tapi, "archive", "--verify-arch", architecture, str(stub)])
    results["stub"] = {"status": "pass" if parsed.returncode == 0 else "fail", "architecture": architecture, "path": str(stub.relative_to(linked))}
else:
    results["stub"] = {"status": "not-applicable" if stub is None else "tool-unavailable"}
# On the official runner compiler diagnostics can contain excerpts from proprietary headers.
# Retain only the numeric/boolean outcomes, not those logs.
if sdk == "apple":
    for log in out.glob("*.log"):
        log.unlink()
(out / "outcomes.json").write_text(json.dumps(results, sort_keys=True, indent=2) + "\n")
