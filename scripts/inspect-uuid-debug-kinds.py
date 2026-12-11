"""Read-only native Mach-O UUID region hypotheses, including classic debug exclusions."""
import hashlib,json,runpy,struct
from pathlib import Path
m=runpy.run_path("scripts/handmade-mold-uuid.py")
info=m["info"]
sha=lambda b:hashlib.sha256(b).digest()
def stamp(b):
    u=bytearray(b[:16]);u[6]=(u[6]&15)|48;u[8]=(u[8]&63)|128
    return bytes(u)
def checked(p):
    b=p.read_bytes()
    assert sha(b).hex()==(p.parent/"SHA256SUMS").read_text().split()[0]
    return b
def regions(b):
    uid,off,_,_,sig=info(b)
    if uid is None:return None,[],{}
    raw=b[:off]+bytes(16)+b[off+16:sig]+bytes(len(b)-sig)
    pos=32;sym=None;linkedit=None;install=None;dysym=None
    for i in range(struct.unpack_from("<I",raw,16)[0]):
        cmd,size=struct.unpack_from("<II",raw,pos)
        if cmd==0x2:sym=(pos,size,*struct.unpack_from("<4I",raw,pos+8))
        if cmd==0xb:dysym=(pos,size)
        if cmd==0xd:
            start=struct.unpack_from("<I",raw,pos+8)[0]
            install=raw[pos+start:pos+size].split(b"\0",1)[0]
        if cmd==0x19 and raw[pos+8:pos+24].rstrip(b"\0")==b"__LINKEDIT":linkedit=(pos,pos+size)
        pos+=size
    stabs=[];strings=[];oso=[]
    if sym:
        p,sz,so,n,st,ss=sym
        for i in range(n):
            at=so+16*i
            strx,typ,sect,desc,value=struct.unpack_from("<IBBHQ",raw,at)
            if typ&0xe0:
                stabs.append((at,at+16))
                if strx and strx<ss:
                    start=st+strx;end=raw.find(b"\0",start,st+ss)
                    if end>=0:strings.append((start,end+1))
                if typ==0x66:oso.append((at,at+16))
    def merge(ranges):
        out=[]
        for a,z in sorted(ranges):
            if out and a<=out[-1][1]:out[-1]=(out[-1][0],max(out[-1][1],z))
            else:out.append((a,z))
        return out
    ex={}
    if stabs:
        ex["stab-nlists"]=merge(stabs)
        ex["stab-strings"]=merge(strings)
        ex["oso-only"]=merge(oso)
        ex["all-stabs"]=merge(stabs+strings)
        if strings and sym:
            p,sz,so,n,st,ss=sym
            pool=(min(a for a,z in strings),max(z for a,z in strings))
            commands=[(p,p+sz)]+([linkedit] if linkedit else [])
            if st+ss-pool[1]<8:pool=(pool[0],st+ss)
            ex["classic"]=merge(stabs+[pool]+commands)
            ex["classic-with-dysym"]=merge(ex["classic"]+([(dysym[0],dysym[0]+dysym[1])] if dysym else []))
    return raw,ex,{"stabs":len(stabs),"oso":len(oso),"installName":install.decode(errors="replace") if install else None}
def match(b):
    uid,_,_,_,_=info(b)
    raw,ex,meta=regions(b)
    if raw is None:return [],meta
    candidates={"full":[raw]}
    for label,ranges in ex.items():
        last=0;parts=[]
        for a,z in ranges:
            if a>last:parts.append(raw[last:a])
            last=z
        if last<len(raw):parts.append(raw[last:])
        candidates[label]=parts
        zero=bytearray(raw)
        for a,z in ranges:zero[a:z]=bytes(z-a)
        candidates[label+"-zero"]=[bytes(zero)]
    salts={"slash-leaf":b"/fixture","bare-leaf":b"fixture","empty":b""}
    if meta["installName"]:
        inst=meta["installName"].encode()
        salts["install-name"]=inst
        salts["install-leaf"]=b"/"+inst.rsplit(b"/",1)[-1]
    hits=[]
    for label,parts in candidates.items():
        flat=b"".join(parts)
        leaf=lambda p:sha(p) if len(p)<32768 else sha(b"".join(sha(p[i:i+16384]) for i in range(0,len(p),16384)))
        domains={"whole":sha(flat),"flat-chunks":leaf(flat),"per-region":b"".join(sha(p) for p in parts),"nested-regions":b"".join(leaf(p) for p in parts),"all-nested":sha(b"".join(leaf(p) for p in parts))}
        for sn,salt in salts.items():
            for method,digest in domains.items():
                if stamp(sha(salt+digest))==uid:hits.append([label,sn,method])
    return hits,meta
rows=[]
for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator"):
    for size in (0,49152):
        for kind in ("executable","dylib","bundle"):
            group={}
            for mode in ("plain","debug","debug-alternate","debug-stripped","signed"):
                ps=[Path(f"inputs/native-uuid-kinds-{r}/{lane}/size{size}/{kind}/{mode}") for r in (1,2)]
                exits=[int((p/"link.exit").read_text()) for p in ps]
                row={"lane":lane,"size":size,"kind":kind,"mode":mode,"exits":exits}
                if exits==[0,0]:
                    a,b=[checked(p/"fixture") for p in ps]
                    hits,meta=match(a);hits2,meta2=match(b)
                    row.update(bytes=len(a),replicasEqual=a==b,uuidReplicasEqual=info(a)[0]==info(b)[0],matches=hits,otherReplicaMatches=hits2,**meta)
                    group[mode]=a
                    if mode=="debug-alternate" and "debug" in group:
                        row["alternateDebugSameUuid"]=info(a)[0]==info(group["debug"])[0]
                rows.append(row);print(json.dumps(row),flush=True)
assert len(rows)==90
controls=[r for r in rows if r["kind"]=="executable" and r["mode"]=="plain"]
assert all(r.get("matches") and r.get("replicasEqual") for r in controls)
Path("report").mkdir(exist_ok=True)
Path("report/uuid-kinds.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Successful configurations",sum(r["exits"]==[0,0] for r in rows),"of",len(rows),"matched both",sum(bool(r.get("matches") and r.get("otherReplicaMatches")) for r in rows))
