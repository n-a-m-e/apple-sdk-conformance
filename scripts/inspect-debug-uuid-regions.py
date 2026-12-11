"""Recover debug exclusion semantics from native region digests and independent output bytes."""
import hashlib,json,runpy,struct,itertools
from pathlib import Path
m=runpy.run_path("scripts/handmade-mold-uuid.py")
info=m["info"]
sha=lambda b:hashlib.sha256(b).digest()
def stamp(d):
    u=bytearray(d[:16]);u[6]=(u[6]&15)|48;u[8]=(u[8]&63)|128
    return bytes(u)
def region_digest(b):
    if len(b)<32768:return sha(b)
    return sha(b"".join(sha(b[i:i+16384]) for i in range(0,len(b),16384)))
def verified(p,manifest="SHA256SUMS"):
    b=p.read_bytes()
    assert sha(b).hex()==(p.parent/manifest).read_text().split()[0],p
    return b
def parse(b):
    uid,off,_,_,sig=info(b)
    raw=b[:off]+bytes(16)+b[off+16:sig]+bytes(len(b)-sig)
    cmds=[];sym=None;dys=None;install=None
    p=32
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,size=struct.unpack_from("<II",b,p)
        row={"cmd":hex(cmd),"start":p,"end":p+size}
        if cmd==0x19:
            name,va,vs,fo,fs=struct.unpack_from("<16s4Q",b,p+8)
            row.update(segment=name.rstrip(b"\0").decode(),fileoff=fo,filesize=fs)
        if cmd==0x2:
            so,n,st,ss=struct.unpack_from("<4I",b,p+8)
            sym=(so,n,st,ss);row.update(symoff=so,nsyms=n,stroff=st,strsize=ss)
        if cmd==0xb:
            dys=struct.unpack_from("<18I",b,p+8)
            row["fields"]=dys
        if cmd==0xd:
            start=struct.unpack_from("<I",b,p+8)[0]
            install=b[p+start:p+size].split(b"\0",1)[0]
        cmds.append(row);p+=size
    entries=[]; strings=[]
    if sym:
        so,n,st,ss=sym
        for i in range(n):
            at=so+16*i
            x,t,se,d,v=struct.unpack_from("<IBBHQ",b,at)
            z=b.find(b"\0",st+x,st+ss) if x<ss else -1
            entries.append({"i":i,"offset":at,"type":hex(t),"strx":x,"value":v,"stringEnd":z+1 if z>=0 else None,"name":b[st+x:z].decode(errors="replace") if z>=0 else None})
        p=st
        while p<st+ss:
            z=b.find(b"\0",p,st+ss)
            if z<0:break
            if z>p:strings.append({"start":p,"end":z+1,"name":b[p:z].decode(errors="replace")})
            p=z+1
    return uid,raw,cmds,sym,entries,strings,install
def gaps(covered,total):
    result=[];last=0
    for a,z in sorted(covered):
        if a>last:result.append((last,a))
        last=max(last,z)
    if last<total:result.append((last,total))
    return result
def hypotheses(b):
    uid,raw,cmds,sym,entries,strings,install=parse(b)
    if not sym:return []
    so,n,st,ss=sym
    stabs=[e for e in entries if int(e["type"],16)&0xe0]
    if not stabs:return []
    # Candidate boundaries are defined by actual table metadata, not traced offsets.
    header=[(c["start"],c["end"]) for c in cmds if c.get("segment")=="__LINKEDIT" or c["cmd"]=="0x2"]
    stabstrings=[(st+e["strx"],e["stringEnd"]) for e in stabs if e["strx"]>1 and e["stringEnd"]]
    oso=[(st+e["strx"],e["stringEnd"]) for e in stabs if e["type"]=="0x66" and e["stringEnd"]]
    source=[(st+e["strx"],e["stringEnd"]) for e in stabs if e["type"]=="0x64" and e["strx"]>1 and e["stringEnd"]]
    candidates={}
    def add(label,ranges):
        candidates[label]=ranges
    add("all-stabs",[(e["offset"],e["offset"]+16) for e in stabs])
    add("oso-entry",[(e["offset"],e["offset"]+16) for e in stabs if e["type"]=="0x66"])
    add("oso-time",[(e["offset"]+8,e["offset"]+16) for e in stabs if e["type"]=="0x66"])
    add("oso-entry-fields",[(e["offset"],e["offset"]+4) for e in stabs if e["type"]=="0x66"]+[(e["offset"]+8,e["offset"]+16) for e in stabs if e["type"]=="0x66"])
    add("oso-time-and-strx-span",[(e["offset"],e["offset"]+16) for e in stabs if e["type"]=="0x66"])
    add("all-stab-strings",stabstrings)
    add("oso-strings",oso)
    add("source-strings",source)
    add("none",[])
    # Explore symbol-table extent and string pool prefix/tail boundaries.
    points={"sym-start":so,"sym-end":so+16*n,"str-start":st,"str-end":st+ss,"file-end":len(raw)}
    for k,rs in (("stab",stabstrings),("oso",oso),("source",source)):
        if rs:
            points[k+"-first"]=min(a for a,z in rs);points[k+"-last"]=max(z for a,z in rs)
    for i,e in enumerate(stabs):
        points[f"stab-entry{i}"]=e["offset"];points[f"stab-entry{i}-end"]=e["offset"]+16
    # Apple may hash only a stable string-pool prefix and exclude a short
    # header-size dependent span. Test observed table-derived boundaries.
    for k,a in points.items():
        for l,z in points.items():
            if a<z:
                add(k+".."+l,[(a,z)])
    def merge(rs):
        out=[]
        for a,z in sorted(rs):
            if out and a<=out[-1][1]:out[-1]=(out[-1][0],max(z,out[-1][1]))
            else:out.append((a,z))
        return out
    salt=b"/"+(install.rsplit(b"/",1)[-1] if install else b"fixture")
    hits=[]
    # In these traces exactly two non-load-command gaps appear. Enumerate
    # two metadata-derived exclusions, not arbitrary byte offsets.
    for (n1,r1),(n2,r2) in itertools.combinations_with_replacement(candidates.items(),2):
        excluded=merge(header+r1+r2)
        parts=[];last=0
        for a,z in excluded:
            if a>last:parts.append(raw[last:a])
            last=z
        if last<len(raw):parts.append(raw[last:])
        if stamp(sha(salt+b"".join(region_digest(p) for p in parts)))==uid:
            hits.append({"rule":[n1,n2],"excluded":excluded})
            if len(hits)>=30:break
    return hits
rows=[]
for size in (0,49152):
    for mode in ("debug","debug-alternate"):
        p=Path(f"inputs/trace-1/size{size}/{mode}")
        b=verified(p/"original","original.sha256")
        trace=json.loads((p/"trace.json").read_text())
        uid,raw,cmds,sym,entries,strings,install=parse(b)
        observed=sorted(set((e["offset"],e["offset"]+e["length"]) for e in trace["events"] if "offset" in e and e["kind"] in ("leaf","global-leaf")))
        excluded=gaps(observed,len(raw))
        # For large regions the observed leaf chunks form one contiguous range.
        merged=[]
        for a,z in observed:
            if merged and a<=merged[-1][1]:merged[-1]=(merged[-1][0],max(z,merged[-1][1]))
            else:merged.append((a,z))
        predicted=stamp(sha(b"/fixture"+b"".join(region_digest(raw[a:z]) for a,z in merged)))==uid
        row={"size":size,"mode":mode,"bytes":len(b),"observed":merged,"excluded":excluded,"predictedFromObservedRegions":predicted,"commands":cmds,"entries":entries,"strings":strings,"gapHex":[raw[a:z].hex() if z-a<=256 else None for a,z in excluded]}
        # Keep metadata compact in logs; full evidence in artifact.
        rows.append(row)
        print(json.dumps(row),flush=True)
assert all(r["predictedFromObservedRegions"] for r in rows)
Path("report").mkdir(exist_ok=True)
Path("report/debug-region-layout.json").write_text(json.dumps(rows,indent=2)+"\n")
# A bounded symbolic hypothesis sweep is run only on a small reference.
b=verified(Path("inputs/trace-1/size0/debug/original"),"original.sha256")
hits=hypotheses(b)
print("Metadata-defined hypotheses",json.dumps(hits),flush=True)
Path("report/debug-region-hypotheses.json").write_text(json.dumps(hits,indent=2)+"\n")
