"""Read-only prediction of native text layout from public ld64 reverse-layout rule."""
import struct, json, tarfile, hashlib
from pathlib import Path

def text_layout(data):
    n, size=struct.unpack_from("<II",data,16)
    pos=32; text=None
    for _ in range(n):
        cmd,length=struct.unpack_from("<II",data,pos)
        assert length>=8 and pos+length<=32+size
        if cmd==0x19:
            seg,va,vs,off,fs,mp,ip,ns,flags=struct.unpack_from("<16s4Q4I",data,pos+8)
            if seg.rstrip(b"\0")==b"__TEXT":
                assert off==0
                sections=[]
                for i in range(ns):
                    sn,sg,addr,length2,off2,align,*_=struct.unpack_from("<16s16sQQ8I",data,pos+72+80*i)
                    if off2 and length2:
                        sections.append(dict(name=sn.rstrip(b"\0").decode(),offset=off2,size=length2,alignment=1<<align))
                text=(fs,sections)
        pos+=length
    assert text is not None
    segment,sections=text
    header=32+size
    assert sections
    # Public ld64 OutputFile::setLoadCommandsPadding lays sections backwards
    # from a segment boundary. Evaluate rather than assuming modern parity.
    reverse=segment
    predictions=[]
    for sec in reversed(sections):
        reverse=(reverse-sec["size"])&-sec["alignment"]
        predictions.append((sec["name"],reverse))
    # Forward placement with the minimum explicit gap needed to match entry
    # gives an independent control, not a reference-derived build setting.
    forward=header
    for sec in sections[:1]:
        forward=(forward+sec["alignment"]-1)&-sec["alignment"]
    return {"headerBytes":header,"textSegmentBytes":segment,"firstSection":sections[0],
            "observedGap":sections[0]["offset"]-header,
            "forwardFirst":forward,"reverseFirst":reverse,
            "reverseMatches":all(next(x["offset"] for x in sections if x["name"]==name)==offset for name,offset in predictions),
            "sections":sections,"reversePrediction":list(reversed(predictions))}

def checked(p,manifest):
    b=p.read_bytes()
    assert hashlib.sha256(b).hexdigest()==manifest.read_text().split()[0]
    return b

def app(p):
    checked(p,p.parent/"SHA256SUMS")
    with tarfile.open(p) as t:
        return t.extractfile("handmade-ios.app/handmade-ios").read()

def predicted_first(row, arch, platform, minimum, floor=False):
    # Hypothesis from the independent platform fixtures: 32-byte default
    # minimum, an additional x86_64 32 bytes and simulator 16 bytes. Explicit
    # headerpad replaces the default minimum. Device uses encrypted page layout.
    reserve=(32 if arch=="x86_64" else 0)+(16 if platform=="ios-simulator" else 0)
    alignment=row["firstSection"]["alignment"]
    if platform=="ios":
        alignment=max(alignment,16384)
    first=row["headerBytes"]+(max(32,minimum) if floor else minimum)+reserve
    return (first+alignment-1)&-alignment

def main():
    root=Path("inputs")
    rows={}
    for lane in ("arm64-ios","arm64-ios-simulator","x86_64-ios-simulator","arm64-macos","x86_64-macos"):
        for mode in ("default","pad10000","pad20000"):
            samples=[checked(root/f"native-uuid-platform-{r}"/lane/mode/"fixture",root/f"native-uuid-platform-{r}"/lane/mode/"SHA256SUMS") for r in (1,2)]
            assert samples[0]==samples[1]
            rows[lane+"/"+mode]=text_layout(samples[0])
    for label,basename,variant in (("native-simulator","sim-native","default"),("linux-align-default","sim-linux","default"),("linux-align-pad50","sim-linux","pad50")):
        samples=[app(root/f"{basename}-{r}"/variant/"payload.tar") for r in (1,2)]
        assert samples[0]==samples[1]
        rows[label]=text_layout(samples[0])
    for label,row in rows.items():
        if "/" in label:
            lane,mode=label.split("/")
            arch,platform=lane.split("-",1)
            minimum=32 if mode=="default" else int(mode.removeprefix("pad"),16)
            row["reservationPrediction"]=predicted_first(row,arch,platform,minimum)
        elif label=="native-simulator":
            row["reservationPrediction"]=predicted_first(row,"x86_64","ios-simulator",32)
        print(label,"header",row["headerBytes"],"segment",row["textSegmentBytes"],"observed",row["firstSection"]["offset"],"forward",row["forwardFirst"],"reverse",row["reverseFirst"],"reverse exact",row["reverseMatches"],"reservation prediction",row.get("reservationPrediction"),"reservation exact",row.get("reservationPrediction")==row["firstSection"]["offset"])
    Path("report").mkdir(exist_ok=True)
    Path("report/native-layout-model.json").write_text(json.dumps(rows,indent=2)+"\n")

if __name__=="__main__":
    main()
