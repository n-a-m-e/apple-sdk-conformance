"""Replay independent LLVM22/23 MIR traces and isolate branch predicate divergence.
No compiler artifacts are modified or used as build inputs.
"""
import hashlib,json,re
from pathlib import Path
root=Path("inputs")
header=re.compile(r"^#?\s*\*\*\* IR Dump After (.+?) \*\*\*",re.M)
branch=re.compile(r"\b(?:G_ICMP|G_BRCOND|G_BR|Bcc|B|CBZ|CBNZ|TBZ|TBNZ)\b")
block=re.compile(r"^\s*(bb\.\d+)(?:[^:\n]*):")
def read_trace(path):
    text=path.read_text(errors="replace")
    heads=list(header.finditer(text))
    records=[]; counts={}
    for i,h in enumerate(heads):
        name=h.group(1).strip().rstrip(":")
        body=text[h.end():heads[i+1].start() if i+1<len(heads) else len(text)]
        if "# Machine code for function main" not in body:
            continue
        counts[name]=counts.get(name,0)+1
        lines=[]; current=""
        for line in body.splitlines():
            match=block.match(line)
            if match: current=match.group(1)
            if branch.search(line) or "successors:" in line or "stack_chk_fail" in line:
                lines.append((current,line.strip()))
        if lines:
            records.append(dict(passName=name,occurrence=counts[name],lines=lines))
    if not records:
        print("Trace headers",len(heads),"machine markers",text.count("# Machine code for function main"),"sample",text[:1500],flush=True)
    assert records,path
    return records
traces={}
for version in (22,23):
    dirs=[root/f"llvm23-codegen-{r}"/"trace" for r in (1,2)]
    objects=[(d/f"llvm{version}.o").read_bytes() for d in dirs]
    assert objects[0]==objects[1]
    parsed=[read_trace(d/f"llvm{version}.passes") for d in dirs]
    assert parsed[0]==parsed[1],(version,"independent branch traces")
    traces[version]=parsed[0]
    print("LLVM",version,"machine dumps",len(parsed[0]),"object SHA256",hashlib.sha256(objects[0]).hexdigest())
maps={v:{(r["passName"],r["occurrence"]):r for r in rs} for v,rs in traces.items()}
rows=[]
for k,a in maps[22].items():
    if k not in maps[23]: continue
    b=maps[23][k]
    if a["lines"]!=b["lines"]:
        row=dict(passName=k[0],occurrence=k[1],llvm22=a["lines"],llvm23=b["lines"])
        rows.append(row)
        if len(rows)<=6 or "InstructionSelect" in k[0]:
            print(json.dumps(row),flush=True)
assert rows,"expected differing branches"
print("First differing common pass snapshot",rows[0]["passName"])
print("Common differing pass snapshots",len(rows))
Path("report").mkdir(exist_ok=True)
Path("report/llvm23-branch-pass-analysis.json").write_text(json.dumps(dict(traces=traces,differences=rows),indent=2)+"\n")
