"""Read actual native linker option inventories and metadata from original historical payloads."""
import hashlib,json,runpy,tarfile
from pathlib import Path
decode=runpy.run_path("scripts/macho-build-metadata.py")["build_metadata"]
rows=[]; options={}
for p in sorted(Path("inputs/native-options").glob("*/")):
    options[p.name]={f.name:f.read_text(errors="replace") for f in sorted(p.glob("*.metadata-option-strings.txt"))}
    helpfile=p/"linker-help.txt"
    if helpfile.is_file(): options[p.name]["helpRelevant"]=[x for x in helpfile.read_text(errors="replace").splitlines() if any(k in x.lower() for k in ("version","metadata","reproduc","build tool"))]
assert len(options)==2
for replica,files in options.items():
    print(json.dumps({"replica":replica,"options":files}),flush=True)
for path in sorted(Path("inputs").rglob("payload.tar")):
    manifest=path.parent/"SHA256SUMS"
    if not manifest.is_file():
        rows.append({"path":str(path),"status":"missing-manifest"});continue
    records={line.split()[-1].removeprefix("./").lstrip("*"):line.split()[0] for line in manifest.read_text().splitlines() if len(line.split())>=2}
    digest=hashlib.sha256(path.read_bytes()).hexdigest()
    assert records.get("payload.tar")==digest,path
    with tarfile.open(path) as t:
        members=[m for m in t.getmembers() if m.isfile() and m.name.removeprefix("./")=="handmade-ios.app/handmade-ios"]
        if len(members)!=1:
            rows.append({"path":str(path),"status":"not-handmade-payload"});continue
        b=t.extractfile(members[0]).read()
    if b[:4]!=b"\xcf\xfa\xed\xfe":
        rows.append({"path":str(path),"status":"not-thin-macho64"});continue
    rows.append({"path":str(path),"status":"verified","payloadSHA256":digest,"executableSHA256":hashlib.sha256(b).hexdigest(),"metadata":decode(b)})
Path("report").mkdir(exist_ok=True)
Path("report/native-option-inventory.json").write_text(json.dumps(options,indent=2)+"\n")
Path("report/historical-tool-metadata.json").write_text(json.dumps(rows,indent=2)+"\n")
groups={}
for r in rows:
    if r["status"]!="verified":continue
    key=json.dumps(r["metadata"],sort_keys=True)
    groups.setdefault(key,[]).append(r["path"])
for key,paths in sorted(groups.items()):
    print(json.dumps({"metadata":json.loads(key),"count":len(paths),"example":paths[0]}),flush=True)
print("Payload observations",len(rows),"verified",sum(r["status"]=="verified" for r in rows),"metadata groups",len(groups))
assert groups
