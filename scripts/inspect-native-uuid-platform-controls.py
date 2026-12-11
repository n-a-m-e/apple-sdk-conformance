"""Analyze native UUIDs across architecture and platform, with exact paired originals."""
from pathlib import Path
import hashlib, json, runpy, struct, uuid

tools=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
info, matches=tools["info"],tools["matches"]
root=Path("inputs")
a,b=(root/f"native-uuid-platform-{r}" for r in (1,2))
for f in ("xcode.txt","linker.txt","fixture.s"):
    assert (a/f).read_bytes()==(b/f).read_bytes()
# Test domains informed by actual Mach-O layout, not arbitrary digest searches.
# Preserve the four default positive controls and report intersections across
# all 15 samples, including those exceeding 64 KiB.
def layout_hypotheses(data, enc):
    uid, off, _, _, sig=info(data)
    zero=data[:off]+bytes(16)+data[off+16:sig]
    pos=32
    segments=[]
    for _ in range(struct.unpack_from("<I",data,16)[0]):
        cmd,size=struct.unpack_from("<II",data,pos)
        if cmd==0x19:
            name,va,vs,fo,fs,mp,ip,ns,fl=struct.unpack_from("<16s4Q4I",data,pos+8)
            if fs and fo+fs<=len(zero):
                segments.append((fo,fo+fs))
        pos+=size
    domains={"complete":zero}
    if enc:
        start,length,_=enc
        if start+length<=len(zero):
            domains["encrypted-range-zero"]=zero[:start]+bytes(length)+zero[start+length:]
            domains["encrypted-range-omitted"]=zero[:start]+zero[start+length:]
    hits=[]
    for domain, raw in domains.items():
        plans={"whole":[raw]}
        for n in (4096,8192,16384,32768,65536,131072,262144,524288,1048576):
            plans[f"fixed-{n}"]=[raw[i:i+n] for i in range(0,len(raw),n)]
        # Compare parallel partitions at worker counts independent of host count.
        for n in (2,4,8,16,32):
            chunk=(len(raw)+n-1)//n
            plans[f"equal-{n}"]=[raw[i:i+chunk] for i in range(0,len(raw),chunk)]
            for align in (4096,16384):
                aligned=((chunk+align-1)//align)*align
                plans[f"aligned-{n}-{align}"]=[raw[i:i+aligned] for i in range(0,len(raw),aligned)]
        if domain=="complete":
            plans["segments"]=[raw[a:b] for a,b in sorted(segments)]
            bounds=sorted({0,len(raw),*(v for pair in segments for v in pair)})
            plans["segment-boundaries"]=[raw[a:b] for a,b in zip(bounds,bounds[1:])]
        for name,chunks in plans.items():
            if not chunks:
                continue
            for form,content in (("digests",b"".join(hashlib.sha256(c).digest() for c in chunks)),
                                 ("raw",b"".join(chunks))):
                for salt_name,salt in (("slash-leaf",b"/fixture"),("leaf",b"fixture"),("none",b"")):
                    h=bytearray(hashlib.sha256(salt+content).digest()[:16])
                    h[6]=(h[6]&15)|48
                    h[8]=(h[8]&63)|128
                    if bytes(h)==uid:
                        hits.append((domain,name,form,salt_name))
    return hits

rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator","arm64-macos","x86_64-macos"):
    for f in ("main.o","profile.txt","sdk-build.txt"):
        assert (a/lane/f).read_bytes()==(b/lane/f).read_bytes(),(lane,f)
    for mode in ("default","pad10000","pad20000"):
        outputs=[]
        for rep in (a,b):
            d=rep/lane/mode
            data=(d/"fixture").read_bytes()
            assert hashlib.sha256(data).hexdigest()==(d/"SHA256SUMS").read_text().split()[0],d
            outputs.append(data)
        assert outputs[0]==outputs[1],(lane,mode)
        data=outputs[0]
        uid,off,versions,commands,sig=info(data)
        assert uid is not None
        enc=None
        pos=32
        for _ in range(struct.unpack_from("<I",data,16)[0]):
            cmd,size=struct.unpack_from("<II",data,pos)
            if cmd in (0x21,0x2c):
                enc=struct.unpack_from("<III",data,pos+8)
            pos+=size
        row={"lane":lane,"mode":mode,"bytes":len(data),"uuid":str(uuid.UUID(bytes=uid)),
             "sha256":hashlib.sha256(data).hexdigest(),"linkerTools":versions,
             "encryption":enc,"pageMatches":matches(data,b"fixture"),"layoutMatches":layout_hypotheses(data,enc)}
        rows.append(row)
        print(lane,mode,"bytes",len(data),"encryption",enc,"UUID",row["uuid"],"matches",row["pageMatches"],"layout",row["layoutMatches"])
for lane in sorted({r["lane"] for r in rows}):
    common=set.intersection(*(set(r["pageMatches"]) for r in rows if r["lane"]==lane))
    print("Common hypotheses",lane,sorted(common))
    print("Common layout hypotheses",lane,sorted(set.intersection(*(set(r["layoutMatches"]) for r in rows if r["lane"]==lane))))
print("Common layout hypotheses across all targets:",sorted(set.intersection(*(set(r["layoutMatches"]) for r in rows))))
Path("report").mkdir(exist_ok=True)
Path("report/native-platform-uuid.json").write_text(json.dumps(rows,indent=2)+"\n")
