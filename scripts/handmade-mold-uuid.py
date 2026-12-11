"""Original read-only Mold UUID diagnostic extracted unchanged from its launcher."""
import hashlib, struct, tarfile, uuid
from pathlib import Path
def unpack(p):
    root=p.parent
    expected=(root/'SHA256SUMS').read_text().split()[0]
    assert hashlib.sha256(p.read_bytes()).hexdigest()==expected,p
    with tarfile.open(p) as t:
        return t.extractfile('handmade-ios.app/handmade-ios').read()
def info(b):
    assert b[:4]==b'\xcf\xfa\xed\xfe'
    n,total=struct.unpack_from('<II',b,16); pos=32
    uid=off=None; tools=[]; commands=[]; sig=len(b)
    for _ in range(n):
        c,s=struct.unpack_from('<II',b,pos)
        assert s>=8 and pos+s<=32+total
        commands.append((hex(c),s))
        if c==0x1b: off=pos+8; uid=b[off:off+16]
        if c==0x32:
            platform,minos,sdk,count=struct.unpack_from('<4I',b,pos+8)
            tools=[(i,f'{v>>16}.{(v>>8)&255}.{v&255}') for i,v in (struct.unpack_from('<2I',b,pos+24+8*j) for j in range(count))]
        if c==0x1d: sig=struct.unpack_from('<I',b,pos+8)[0]
        pos+=s
    return uid,off,tools,commands,sig
def recovered_uuid(b,name=b'handmade-ios',salt=b'',allow_signed=False):
    """Recovered modern unsigned non-debug domain, validated through 16941640 bytes."""
    uid,off,_,_,sig=info(b)
    if uid is None or (sig!=len(b) and not allow_signed) or len(b)>16941640: return None
    domain=b[:off]+bytes(16)+b[off+16:sig]+bytes(len(b)-sig)
    sha=lambda x:hashlib.sha256(x).digest()
    inner=sha(domain) if len(domain)<32768 else sha(b"".join(sha(domain[i:i+16384]) for i in range(0,len(domain),16384)))
    digest=bytearray(sha(b"/"+name+salt+inner)[:16])
    digest[6]=(digest[6]&15)|48; digest[8]=(digest[8]&63)|128
    return bytes(digest)
def matches(b,name=b'handmade-ios'):
    uid,off,_,_,sig=info(b)
    if uid is None: return []
    # Reconstruct the hash input only; never write a modified executable.
    domain=b[:off]+bytes(16)+b[off+16:sig]
    hits=[]
    for page in (4096,16384,8192,65536):
        for padded in (False,True):
            hashes=b''.join(hashlib.sha256(domain[i:i+page].ljust(page,b'\0') if padded else domain[i:i+page]).digest() for i in range(0,len(domain),page))
            for label,salt in [('empty',b''),('leaf',name),('slash-leaf',b'/'+name),('nul-leaf',name+b'\0')]:
                for order,data in [('prefix',salt+hashes),('suffix',hashes+salt)]:
                    v=bytearray(hashlib.sha256(data).digest()[:16])
                    v[6]=(v[6]&15)|(uid[6]&240); v[8]=(v[8]&63)|128
                    if bytes(v)==uid: hits.append((page,padded,label,order))
    return hits
def extended(b,name):
    uid,off,_,_,sig=info(b)
    if uid is None: return []
    data=b[:off]+bytes(16)+b[off+16:sig]
    boundaries={0,len(data)}; section_bounds={0,len(data)}
    ranges=[]; sections=[]
    pos=32
    for _ in range(struct.unpack_from('<I',b,16)[0]):
        cmd,size=struct.unpack_from('<II',b,pos)
        if cmd==0x19:
            seg,va,vs,p,n,mp,ip,ns,fl=struct.unpack_from('<16s4Q4I',b,pos+8)
            if n and p+n<=len(data):
                boundaries.update((p,p+n)); ranges.append((p,p+n))
            for i in range(ns):
                sn,sg,addr,length,p=struct.unpack_from('<16s16sQQI',b,pos+72+80*i)
                if p and length and p+length<=len(data):
                    section_bounds.update((p,p+length)); sections.append((p,p+length))
        pos+=size
    def split(bounds):
        return [data[a:z] for a,z in zip(sorted(bounds),sorted(bounds)[1:]) if a<z]
    plans={'whole':[data],'segments':split(boundaries),'segment-ranges':[data[a:z] for a,z in sorted(ranges)],'sections':split(section_bounds),'section-ranges':[data[a:z] for a,z in sorted(sections)]}
    # Explicit, bounded layout-derived chunk sizes and parallel partitions.
    sizes={2**i for i in range(9,25)}
    sizes.update(p for p in boundaries|section_bounds if p)
    sizes.update((len(data)+n-1)//n for n in range(2,33))
    for size in sorted(sizes):
        plans[f'chunk-{size}']=[data[i:i+size] for i in range(0,len(data),size)]
    hits=[]
    for label,parts in plans.items():
        for inner in ('sha256','sha1','md5','sha512'):
            flat=b''.join(hashlib.new(inner,p).digest() for p in parts)
            for sl,salt in [('empty',b''),('leaf',name),('slash-leaf',b'/'+name),('slash-leaf-nul',b'/'+name+b'\0')]:
                for outer in ('sha256','sha1','md5','sha512'):
                    for order,payload in [('prefix',salt+flat),('suffix',flat+salt)]:
                        v=bytearray(hashlib.new(outer,payload).digest()[:16])
                        v[6]=(v[6]&15)|48; v[8]=(v[8]&63)|128
                        if bytes(v)==uid: hits.append((label,inner,outer,sl,order))
    print('  extended input length',len(data),'segment boundaries',sorted(boundaries),'extended matches',hits)
    return hits
def inspect(label,b,name=b'handmade-ios'):
    u,off,tools,commands,sig=info(b)
    m=matches(b,name)
    print(label,'uuid',str(uuid.UUID(bytes=u)) if u else 'absent','tools',tools,'page-hash matches',m)
    if ('/Apple-modern' in label or label.startswith('fresh-native-')) and u is not None and not label.endswith('/random-uuid'): extended(b,name)
    return set(m)
def main():
    common=None
    for target in ('arm64-apple-ios17.0','x86_64-apple-ios17.0-simulator'):
        a=Path(f'native/native-tools-{target}-1')
        b=Path(f'native/native-tools-{target}-2')
        n=a/'default/payload.tar'; q=b/'default/payload.tar'
        assert n.read_bytes()==q.read_bytes()
        ref=unpack(n); assert ref==unpack(q)
        h=inspect(target+'/Apple-modern',ref)
        common=h if common is None else common&h
        for route in ('classic','open-ld64'):
            p=a/route/'payload.tar'; q=b/route/'payload.tar'
            if p.exists() and q.exists() and p.read_bytes()==q.read_bytes(): inspect(target+'/Apple-'+route,unpack(p))
        for tool in ('mold-rust','mold-macho'):
            root=Path(f'mold/alternative-{tool}--{target}-1')
            other=Path(f'mold/alternative-{tool}--{target}-2')
            if not root.is_dir() or not other.is_dir():
                print(tool,target,'missing artifacts');continue
            for p in sorted(root.glob('*/*/payload.tar')):
                q=other/p.relative_to(root)
                if not q.exists(): print(p,'missing replica');continue
                c=unpack(p); d=unpack(q)
                label=f'{target}/{tool}/{p.parent.parent.name}/{p.parent.name}'
                h=inspect(label,c)
                print('  replicas equal',p.read_bytes()==q.read_bytes(),'bytes different vs Apple',sum(x!=y for x,y in zip(ref,c))+abs(len(ref)-len(c)))
                print('  Apple commands',info(ref)[3],'Mold commands',info(c)[3])
                print('  differing load command order/size',info(ref)[3]!=info(c)[3])
                if p.parent.parent.name=='minidarwin' and p.parent.name=='binder-absent':
                    print('  file lengths',len(ref),len(c))
                    print('  first 100 differing file offsets (zero-based)',[i for i,(x,y) in enumerate(zip(ref,c)) if x!=y][:100])
        print()
    for r in (1,2):
        root=Path(f'probes/modern-native-{r}')
        if not root.is_dir(): print('Fresh native replica',r,'not yet available');continue
        samples={p.parent.name:p.read_bytes() for p in (root/'probes').glob('*/output')}
        for k,b in sorted(samples.items()):
            h=inspect(f'fresh-native-{r}/{k}',b,b'handmade-other' if k=='other-leaf' else b'handmade-ios')
            if k not in ('random-uuid','no-uuid'): common=h if common is None else common&h
        for k in ('repeat-path','other-directory','other-leaf'):
            if 'same-path' in samples and k in samples:
                x,y=samples['same-path'],samples[k]
                print('fresh native same-path vs',k,'UUID equal',info(x)[0]==info(y)[0],'raw identical',x==y)
    print('Common page-hash hypotheses across native deterministic samples:', sorted(common or set()))

if __name__ == "__main__":
    main()
