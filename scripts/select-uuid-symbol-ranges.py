"""Select only relevant native text symbols; no binary bytes are extracted."""
import json,re,sys
from pathlib import Path
items=[]
for l in Path(sys.argv[1]).read_text().splitlines():
    m=re.match(r"^([0-9a-fA-F]+)\s+\(__TEXT,__text\).*?\s(\S+)$",l.strip())
    if m: items.append((int(m[1],16),m[2]))
addresses=sorted(set(a for a,_ in items))
rows=[]
for address,name in items:
    if not ("updateContentUUID" in name or "getUUIDContentRegions" in name): continue
    if ".cold." in name: continue
    if "updateContentUUID" in name and "block_invoke" not in name and not name.startswith("__ZNK2ld17LayoutLinkedImage"): continue
    nxt=next((x for x in addresses if x>address),address+0x500)
    rows.append({"name":name,"start":address,"end":min(nxt,address+0x1800)})
assert rows,"No relevant native linker text symbols"
print(json.dumps(rows,indent=2))
