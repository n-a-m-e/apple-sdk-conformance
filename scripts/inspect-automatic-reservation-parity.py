"""Compare automatic reservation against original explicit-pad50 and native evidence."""
import json,runpy,tarfile
from pathlib import Path
from collections import Counter
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
compare,verified=m["compare"],m["verified"]
root=Path("inputs")
def read_pair(prefix,variant):
    rows=[]
    for rep in (1,2):
        p=root/f"{prefix}-{rep}"
        obj=verified(p/"main.o",p/"object.sha256")
        archive=verified(p/variant/"payload.tar",p/variant/"SHA256SUMS")
        with tarfile.open(p/variant/"payload.tar") as t:
            executable=t.extractfile("handmade-ios.app/handmade-ios").read()
        rows.append((obj,archive,executable,(p/"profile.json").read_bytes(),(p/"source-hash.txt").read_bytes()))
    assert rows[0]==rows[1],prefix
    return rows[0]
n=read_pair("sim-native","default")
p=read_pair("sim-explicit","pad50")
a=read_pair("sim-auto","default")
assert n[0]==p[0]==a[0]
assert n[3:]==p[3:]==a[3:]
result={}
for label,left,right in (("native-explicit",n,p),("native-automatic",n,a),("explicit-automatic",p,a)):
    row=compare(left[2],right[2])
    row["regions"]=dict(Counter(x["region"] for x in row["differences"]))
    row["strictPayloadEqual"]=left[1]==right[1]
    result[label]=row
    print(label,"sizes",row["sizes"],"differing bytes",row["overlapDifferences"],"regions",row["regions"],"changed sections",len(row["sectionsChanged"]),"strict payload",row["strictPayloadEqual"])
assert a==p,"Automatic reservation differs from the original explicit padding output"
assert result["native-automatic"]["regions"]=={"LC_UUID":16,"LC_BUILD_VERSION":4}
Path("report").mkdir(exist_ok=True)
Path("report/automatic-reservation-parity.json").write_text(json.dumps(result,indent=2)+"\n")
