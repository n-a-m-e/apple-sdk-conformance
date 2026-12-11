"""Read-only UUID domain controls; retain positive controls and report every failure."""
import hashlib, json, runpy, struct
from pathlib import Path
from collections import Counter

info=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))["info"]
root=Path("inputs")
lanes=("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator","arm64-macos","x86_64-macos")

def verified(path):
    data=path.read_bytes()
    assert hashlib.sha256(data).hexdigest()==(path.parent/"SHA256SUMS").read_text().split()[0],path
    return data

def pair(paths):
    a,b=map(verified,paths)
    assert a==b,paths
    return a

def hypotheses(data):
    uid,off,_,_,sig=info(data)
    assert uid is not None
    base=data[:off]+bytes(16)+data[off+16:sig]
    domains={"original":base}
    pos=32; starts=[]; enc=None
    n,total=struct.unpack_from("<II",base,16)
    end=32+total
    for _ in range(n):
        cmd,size=struct.unpack_from("<II",base,pos)
        if cmd in (0x21,0x2c):
            enc=pos
        if cmd==0x19:
            seg,va,vs,fo,fs,mp,ip,ns,flags=struct.unpack_from("<16s4Q4I",base,pos+8)
            for i in range(ns):
                sn,sg,addr,length,offset,*_=struct.unpack_from("<16s16sQQ8I",base,pos+72+80*i)
                if offset and length and sg.rstrip(b"\0")==b"__TEXT":
                    starts.append(offset)
        pos+=size
    if starts:
        first=min(starts)
        assert end<=first<=len(base)
        domains["header-gap-zero"]=base[:end]+bytes(first-end)+base[first:]
        domains["header-gap-omitted"]=base[:end]+base[first:]
    if enc is not None:
        domains["encryption-fields-zero"]=base[:enc+8]+bytes(12)+base[enc+20:]
        domains["encryption-offset-size-zero"]=base[:enc+8]+bytes(8)+base[enc+16:]
    hits=[]
    salt=b"/fixture"
    for domain,raw in domains.items():
        for page in (4096,8192,16384,32768,65536,131072):
            chunks=[raw[i:i+page] for i in range(0,len(raw),page)]
            for mode,parts in (
                ("full",chunks),
                ("omit-zero-chunks",[c for c in chunks if any(c)]),
                ("trim-zero-tail",[c.rstrip(b"\0") for c in chunks]),
                ("trim-zero-edges",[c.strip(b"\0") for c in chunks]),
                ("padded",[c.ljust(page,b"\0") for c in chunks]),
            ):
                digests=b"".join(hashlib.sha256(c).digest() for c in parts)
                h=bytearray(hashlib.sha256(salt+digests).digest()[:16])
                h[6]=(h[6]&15)|48
                h[8]=(h[8]&63)|128
                if bytes(h)==uid:
                    hits.append((domain,page,mode))
    return hits

def main():
    rows=[]
    for lane in lanes:
        for fixture in ("plain","aligned"):
            for mode in ("default","pad0","pad10","pad40","pad80"):
                data=pair([root/f"native-padding-sweep-{r}"/lane/fixture/mode/"fixture" for r in (1,2)])
                rows.append({"lane":lane,"fixture":fixture,"mode":mode,"bytes":len(data),"matches":hypotheses(data)})
        for mode in ("default","pad10000","pad20000"):
            data=pair([root/f"native-uuid-platform-{r}"/lane/mode/"fixture" for r in (1,2)])
            rows.append({"lane":lane,"fixture":"original","mode":mode,"bytes":len(data),"matches":hypotheses(data)})
    assert len(rows)==65
    for row in rows:
        print(row["lane"],row["fixture"],row["mode"],row["bytes"],"matches",row["matches"])
    # The original four non-device positive controls must remain positive.
    assert all(r["matches"] for r in rows if r["fixture"]=="original" and r["mode"]=="default" and r["lane"]!="arm64-ios")
    for lane in lanes:
        subset=[r for r in rows if r["lane"]==lane]
        print("Matched observations",lane,sum(bool(r["matches"]) for r in subset),"of",len(subset))
    print("Common hypotheses",sorted(set.intersection(*(set(r["matches"]) for r in rows))))
    print("Hypothesis counts",Counter(h for r in rows for h in r["matches"]))
    Path("report").mkdir(exist_ok=True)
    Path("report/uuid-domain-controls.json").write_text(json.dumps(rows,indent=2)+"\n")

if __name__=="__main__":
    main()
