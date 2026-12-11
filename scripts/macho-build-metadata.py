"""Read-only Mach-O build metadata for object and final linked images."""
import struct

def build_metadata(b):
    assert b[:4]==b"\xcf\xfa\xed\xfe"
    count,total=struct.unpack_from("<II",b,16)
    pos=32; rows=[]
    assert pos+total<=len(b)
    for _ in range(count):
        cmd,size=struct.unpack_from("<II",b,pos)
        assert size>=8 and pos+size<=32+total
        if cmd==0x32:
            platform,minimum,sdk,n=struct.unpack_from("<4I",b,pos+8)
            assert size==24+8*n
            tools=[list(struct.unpack_from("<II",b,pos+24+8*i)) for i in range(n)]
            rows.append({"command":"LC_BUILD_VERSION","size":size,"platform":platform,"minimum":minimum,"sdk":sdk,"ntools":n,"tools":tools})
        elif cmd in (0x24,0x25,0x2f,0x30):
            minimum,sdk=struct.unpack_from("<II",b,pos+8)
            rows.append({"command":hex(cmd),"size":size,"minimum":minimum,"sdk":sdk,"tools":[]})
        pos+=size
    assert pos==32+total
    return rows
