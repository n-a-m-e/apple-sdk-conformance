"""Inspect verified unmodified executables; no normalization or output rewriting."""
import struct, tarfile, hashlib, json, os
from pathlib import Path
from collections import Counter

out=Path("report");out.mkdir(exist_ok=True)
def read(p):
    with tarfile.open(p) as t:
        return t.extractfile("handmade-ios.app/handmade-ios").read()
def pair(a,b):
    assert a.read_bytes()==b.read_bytes(), (a,b)
    return read(a)
def parse(b):
    assert b[:4]==b"\xcf\xfa\xed\xfe"
    n=struct.unpack_from("<I",b,16)[0]
    off=32; regions={"header":(0,32)}; details={}; sym=None; strings=None
    for _ in range(n):
        cmd,sz=struct.unpack_from("<II",b,off)
        label=f"LC_{cmd:x}"
        if cmd==0x19:
            name,va,vs,fo,fs,mp,ip,ns,fl=struct.unpack_from("<16s4Q4I",b,off+8)
            name=name.rstrip(b"\0").decode()
            label+="/"+name
            details[label]=[va,vs,fo,fs,mp,ip,ns,fl]
            regions[label]=(off,off+72)
            pos=off+72
            for _ in range(ns):
                sn,sg,addr,size,fo,al,ro,nr,flags,r1,r2,r3=struct.unpack_from("<16s16sQQ8I",b,pos)
                k=sg.rstrip(b"\0").decode()+"/"+sn.rstrip(b"\0").decode()
                regions["section-header:"+k]=(pos,pos+80)
                if fo and size:regions["section:"+k]=(fo,fo+size)
                details["section-header:"+k]=[addr,size,fo,al,ro,nr,flags,r1,r2,r3]
                if k.endswith("/__unwind_info"):
                    raw=b[fo:fo+size]
                    hdr=struct.unpack_from("<7I",raw)
                    common=struct.unpack_from("<"+"I"*hdr[2],raw,hdr[1])
                    idx=[struct.unpack_from("<3I",raw,hdr[5]+12*i) for i in range(hdr[6])]
                    pages=[]
                    for f,p,l in idx[:-1]:
                        kind=struct.unpack_from("<I",raw,p)[0]
                        if kind==3:
                            _,eo,ec,co,cc=struct.unpack_from("<I4H",raw,p)
                            pages.append([kind,eo,ec,co,cc,list(struct.unpack_from("<"+"I"*ec,raw,p+eo)),list(struct.unpack_from("<"+"I"*cc,raw,p+co))])
                        else:
                            _,eo,ec=struct.unpack_from("<I2H",raw,p)
                            pages.append([kind,eo,ec,[struct.unpack_from("<2I",raw,p+eo+i*8) for i in range(ec)]])
                    details["unwind-decoded"]={"header":hdr,"common":common,"index":idx,"pages":pages}
                pos+=80
        else:
            regions[label]=(off,off+sz)
            details[label]=b[off+8:off+sz].hex()
            if cmd in (0x80000034,0x80000033,0x26,0x29):
                fo,fs=struct.unpack_from("<II",b,off+8)
                if fs:regions["data:"+label]=(fo,fo+fs)
            if cmd==2:
                so,ns,st,ss=struct.unpack_from("<4I",b,off+8)
                regions["symbol-table"]=(so,so+16*ns)
                regions["string-table"]=(st,st+ss)
                strings=b[st:st+ss]
                sym=[struct.unpack_from("<IBBHQ",b,so+16*i) for i in range(ns)]
                details["symbols-decoded"]=[(strings[si:].split(b"\0",1)[0].decode(errors="replace"),si,ty,se,de,va) for si,ty,se,de,va in sym]
            if cmd==0xb:
                io,ns=struct.unpack_from("<II",b,off+56)
                regions["indirect-symbol-table"]=(io,io+4*ns)
        off+=sz
    return regions,details
def compare(label,a,b):
    ra,da=parse(a); rb,db=parse(b)
    differences=[]
    for k in sorted(ra.keys()|rb.keys()):
        x=ra.get(k);y=rb.get(k)
        av=a[slice(*x)] if x else b""; bv=b[slice(*y)] if y else b""
        if av!=bv:
            differences.append({"region":k,"native_offset":x,"candidate_offset":y,"native_size":len(av),"candidate_size":len(bv),"different_bytes":sum(i!=j for i,j in zip(av,bv))+abs(len(av)-len(bv)),"native_hex":av.hex() if len(av)<=512 else None,"candidate_hex":bv.hex() if len(bv)<=512 else None})
    fielddiff={k:{"native":da.get(k),"candidate":db.get(k)} for k in da.keys()|db.keys() if da.get(k)!=db.get(k)}
    ranges=[]
    for i,(av,bv) in enumerate(zip(a,b)):
        if av!=bv:
            if ranges and ranges[-1][1]==i:ranges[-1][1]+=1
            else:ranges.append([i,i+1])
    data={"region_differences":differences,"field_differences":fielddiff,"absolute_ranges":ranges,"absolute_difference":sum(y-x for x,y in ranges)+abs(len(a)-len(b))}
    (out/f"{label}.json").write_text(json.dumps(data,indent=2))
    lines=[f"{label}: {data['absolute_difference']} bytes differ",*[f"{d['region']}: {d['different_bytes']} bytes; native {d['native_size']}, candidate {d['candidate_size']}" for d in differences]]
    if label.startswith("classic-"):
        lines.append("LC_BUILD_VERSION: "+json.dumps(fielddiff.get("LC_32")))
    if label.startswith("modern-"):
        for k in ("unwind-decoded","symbols-decoded","LC_32","LC_2a","LC_2c","LC_80000034","LC_80000033"):
            if k in fielddiff:lines.append(f"{k}: {json.dumps(fielddiff[k])}")
    if label.startswith("modern-"):
        for d in differences:
            if d["region"] in ("data:LC_80000033","data:LC_80000034","symbol-table","string-table","section:__TEXT/__unwind_info","LC_32","LC_c","LC_1b"):
                lines.append(f"{d['region']} native={d['native_hex']} candidate={d['candidate_hex']}")
    return "\n".join(lines)
if __name__ == "__main__":
    if os.environ.get("MULTI_VERSION") == "1":
        lines=[]
        baseline=None
        candidates={}
        for version in range(17,24):
            a=Path(f"modified/minidarwin-native-experiment-llvm{version}-1")
            b=Path(f"modified/minidarwin-native-experiment-llvm{version}-2")
            if not (a/"report.tsv").is_file() or not (b/"report.tsv").is_file():
                lines.append(f"LLVM {version}: missing report");continue
            for f in ("inputs.sha256","profile.json","source-hash.txt","linker-version.txt","native.tar"):
                assert (a/f).read_bytes()==(b/f).read_bytes(),(version,f)
            native=pair(a/"native.tar",b/"native.tar")
            if baseline is None:baseline=native
            assert native==baseline
            variant=os.environ.get("DIFF_VARIANT","modern-unwind-symbols")
            p=a/variant/"payload.tar";q=b/variant/"payload.tar"
            if not p.is_file() or not q.is_file():
                for root in (a,b):
                    log=root/"baseline/link.log"
                    lines.append(f"LLVM {version} {root.name}: no baseline payload; "+(log.read_text()[:3000] if log.is_file() else "missing log"))
                continue
            candidate=pair(p,q)
            for root in (a,b):
                for f in ("main.o","original.tbd","linked-input.tbd","sysroot.hash"):
                    assert (a/f).read_bytes()==(b/f).read_bytes(),(version,f)
                expected=(root/variant/"SHA256SUMS").read_text().split()[0]
                assert hashlib.sha256((root/variant/"payload.tar").read_bytes()).hexdigest()==expected
            candidates[version]=candidate
            lines.append(compare(f"modern-llvm{version}",native,candidate))
            # Report which absolute differences remain outside the two metadata fields.
            nr,_=parse(native); cr,_=parse(candidate)
            metadata=[nr["LC_1b"],nr["LC_32"]]
            assert len(native)==len(candidate)
            remaining=[i for i,(x,y) in enumerate(zip(native,candidate)) if x!=y and not any(lo<=i<hi for lo,hi in metadata)]
            lines.append(f"LLVM {version}: differences outside UUID/build-version commands: {len(remaining)}")
            # Verify that the entire application archive differs only inside its
            # executable member, not in the plist or deterministic archive headers.
            with tarfile.open(a/"native.tar") as nt, tarfile.open(p) as ct:
                nm=nt.getmembers(); cm=ct.getmembers()
                assert [(m.name,m.size,m.mode,m.mtime,m.uid,m.gid,m.type) for m in nm]==[(m.name,m.size,m.mode,m.mtime,m.uid,m.gid,m.type) for m in cm]
                ex=nt.getmember("handmade-ios.app/handmade-ios")
                offset=ex.offset_data
                na=(a/"native.tar").read_bytes(); ca=p.read_bytes()
                outside=sum(x!=y for x,y in zip(na[:offset],ca[:offset]))+sum(x!=y for x,y in zip(na[offset+ex.size:],ca[offset+ex.size:]))+abs(len(na)-len(ca))
                lines.append(f"LLVM {version}: archive differences outside executable: {outside}")
            # A read-only hash test of the reference itself. Do not copy reference
            # UUID/version into a candidate or produce a normalized payload.
            if version==17:
                u0,u1=nr["LC_1b"]; u0+=8
                uid=native[u0:u1]
                for domain,data in (("whole-file",native),("header-and-sections",native[:nr["LC_19/__LINKEDIT"][0]])):
                    if domain!="whole-file": continue
                    matches=[]
                    for alg in ("md5","sha1","sha256","sha384","sha512"):
                        for prefix in (b"",b"/handmade-ios",b"handmade-ios",b"handmade-ios\\0",b"/handmade-ios\\0"):
                            for field in (b"",bytes(16)):
                                for suffix in (b"",b"handmade-ios",b"/handmade-ios"):
                                    h=hashlib.new(alg)
                                    for piece in (prefix,data[:u0],field,data[u1:],suffix): h.update(piece)
                                    digest=h.digest()
                                    for offset in (0,len(digest)-16):
                                        d=bytearray(digest[offset:offset+16])
                                        for mode in ("raw","rfc4122-v3","rfc4122-v5"):
                                            v=bytearray(d)
                                            if mode!="raw":
                                                v[6]=(v[6]&15)|(0x30 if mode.endswith("3") else 0x50)
                                                v[8]=(v[8]&63)|128
                                            if v==uid:matches.append((alg,prefix.hex(),len(field),suffix.hex(),offset,mode))
                    lines.append("Native modern UUID reference-only digest matches: "+json.dumps(matches))
        for v,a in candidates.items():
            for w,b in candidates.items():
                if v<w:
                    n=sum(x!=y for x,y in zip(a,b))+abs(len(a)-len(b))
                    lines.append(f"LLVM {v} vs {w}: {n} raw differing bytes")
    else:
        a=Path("modified/minidarwin-native-experiment-1"); b=Path("modified/minidarwin-native-experiment-2")
        native=pair(a/"native.tar",b/"native.tar")
        candidate=pair(a/"combined32/payload.tar",b/"combined32/payload.tar")
        lines=[compare("modern-combined32",native,candidate)]
        c=Path("classic/current-cctools-1");d=Path("classic/current-cctools-2")
        classic=pair(c/"native-classic.tar",d/"native-classic.tar")
        for sdk in ("apple-sdk-gen","puredarwin","minidarwin"):
            p=Path("direct")/sdk/"direct-default/payload.tar"
            if (c/p).exists() and (d/p).exists():lines.append(compare("classic-"+sdk,classic,pair(c/p,d/p)))
    msg="\n\n".join(lines);print(msg);(out/"summary.txt").write_text(msg)
    with open(os.environ["GITHUB_STEP_SUMMARY"],"a") as f:f.write("~~~\n"+msg+"\n~~~\n")
