"""Diagnostic only: change original writer source before building, never edit output images."""
import hashlib,json,sys
from pathlib import Path
config=json.loads(Path(sys.argv[4] if len(sys.argv)>4 else "ci/apple-metadata-compatibility.json").read_text())
root=Path(sys.argv[1]); tool=sys.argv[2]; evidence=Path(sys.argv[3])
family="mold-macho" if tool=="mold-completeuuid" else tool
spec=config["families"][family]
if "alias" in spec: spec=config["families"][spec["alias"]]
p=root/spec["path"]; original=p.read_bytes(); s=original.decode()
for old,new in spec["replacements"]:
    assert s.count(old)==1,(tool,spec["path"],old)
    s=s.replace(old,new)
p.write_text(s)
evidence.mkdir(parents=True,exist_ok=True)
(evidence/"metadata-compatibility.json").write_text(json.dumps({"classification":"synthetic-tool-identity-diagnostic-only","actualLinker":tool,"reference":config["reference"],"sourcePath":spec["path"],"beforeSHA256":hashlib.sha256(original).hexdigest(),"afterSHA256":hashlib.sha256(p.read_bytes()).hexdigest()},indent=2)+"\n")
