"""Compare non-LLVM diagnostic relinks against verified native originals.
Never count failed, signed, wrong-target, or nonreproducible outputs as parity.
"""
import json,struct,runpy,hashlib,os
from pathlib import Path
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
root=Path("inputs")
artifact_prefix=os.environ.get("NON_LLVM_ARTIFACT_PREFIX","non-llvm")
rows=[]
plan=json.loads(os.environ["NON_LLVM_PLAN"])
for tool in [t["id"] for t in plan["tools"]]:
    pair=[root/f"{artifact_prefix}-{tool}-{r}" for r in (1,2)]
    if not all((p/"linker.sha256").is_file() for p in pair):
        rows.append(dict(tool=tool,status="setup-failed-or-missing")); continue
    assert len({(p/"linker.sha256").read_text().split()[0] for p in pair})==1
    for expected in plan["profiles"]:
        profile=expected["id"]
        refroot=Path("native")/profile
        if not all((p/profile/"profile.json").is_file() for p in pair):
            rows.append(dict(tool=tool,profile=profile,status="missing-profile")); continue
        configs=json.loads((pair[0]/profile/"profile.json").read_text())
        assert (pair[0]/profile/"profile.json").read_bytes()==(pair[1]/profile/"profile.json").read_bytes()
        assert configs==expected,(tool,profile,"profile provenance")
        leaf=configs["leaf"]
        for arch in configs["archs"]:
            for source in configs.get("sources",["asm","c"]):
                for variant in ("executable","executable-no-uuid"):
                    ds=[p/profile/arch/source/variant for p in pair]
                    ns=[refroot/str(r)/arch/source/variant for r in (1,2)]
                    native=[m["verified"](p/leaf,p/"SHA256SUMS") for p in ns]
                    assert native[0]==native[1]
                    row=dict(tool=tool,profile=profile,arch=arch,source=source,variant=variant)
                    if configs.get("freshNasm"):
                        inputs=[p.parent for p in ds]
                        if all((p/"fresh-inputs.sha256").is_file() for p in inputs):
                            for p in inputs:
                                manifest={name:digest for digest,name in (line.split() for line in (p/"fresh-inputs.sha256").read_text().splitlines())}
                                assert set(manifest)=={"main.asm","fresh.o"}
                                assert all(hashlib.sha256((p/name).read_bytes()).hexdigest()==digest for name,digest in manifest.items())
                            objects=[(p/"fresh.o").read_bytes() for p in inputs]
                            assert objects[0]==objects[1]
                            assert (inputs[0]/"main.asm").read_bytes()==(inputs[1]/"main.asm").read_bytes()
                            assert all((p/"object-origin.txt").read_text().strip()=="fresh-nasm" for p in inputs)
                            assert len({(p/"assembler-digest.txt").read_text() for p in inputs})==1
                            assert all((p/"object-digest.txt").read_text().strip()==hashlib.sha256(objects[0]).hexdigest() for p in inputs)
                            native_objects=[m["verified"](p.parent/"main.o",p.parent/"object.sha256") for p in ns]
                            assert native_objects[0]==native_objects[1]
                            row.update(objectOrigin="fresh-nasm",objectEqual=objects[0]==native_objects[0],objectSha256=hashlib.sha256(objects[0]).hexdigest())
                    if configs.get("freshRsasm"):
                        inputs=[p.parent for p in ds]
                        if all((p/"fresh-inputs.sha256").is_file() for p in inputs):
                            for i,p in enumerate(inputs):
                                manifest={name:digest for digest,name in (line.split() for line in (p/"fresh-inputs.sha256").read_text().splitlines())}
                                assert set(manifest)=={"main.s","fresh.o"}
                                assert all(hashlib.sha256((p/name).read_bytes()).hexdigest()==digest for name,digest in manifest.items())
                                assert (p/"main.s").read_bytes()==(refroot/str(i+1)/f"{arch}.s").read_bytes()
                                assert (p/"object-origin.txt").read_text().strip()=="fresh-rsasm"
                                assert (p/"object-digest.txt").read_text().strip()==manifest["fresh.o"]
                            assert (inputs[0]/"assembler-digest.txt").read_bytes()==(inputs[1]/"assembler-digest.txt").read_bytes()
                            for p in inputs:
                                assert hashlib.sha256((p/"assembler.Cargo.lock").read_bytes()).hexdigest()==(p/"assembler-lock.sha256").read_text().strip()
                            assert (inputs[0]/"assembler.Cargo.lock").read_bytes()==(inputs[1]/"assembler.Cargo.lock").read_bytes()
                            objects=[(p/"fresh.o").read_bytes() for p in inputs]
                            assert objects[0]==objects[1]
                            native_objects=[m["verified"](p.parent/"main.o",p.parent/"object.sha256") for p in ns]
                            assert native_objects[0]==native_objects[1]
                            row.update(objectOrigin="fresh-rsasm",objectEqual=objects[0]==native_objects[0],objectSha256=hashlib.sha256(objects[0]).hexdigest())
                    if configs.get("freshCproc"):
                        inputs=[p.parent for p in ds]
                        if all((p/"fresh-inputs.sha256").is_file() for p in inputs):
                            for p in inputs:
                                manifest={name:digest for digest,name in (line.split() for line in (p/"fresh-inputs.sha256").read_text().splitlines())}
                                assert set(manifest)=={"main.c","main.qbe","main.s","fresh.o"}
                                assert all(hashlib.sha256((p/name).read_bytes()).hexdigest()==digest for name,digest in manifest.items())
                            assert all((inputs[0]/name).read_bytes()==(inputs[1]/name).read_bytes() for name in manifest)
                            origin="fresh-cproc-qbe-"+configs.get("assembler","yasm")
                            if configs.get("qbeGo"): origin="fresh-cproc-qbego-rsasm"
                            if configs.get("assembler")=="rsasm":
                                for p in inputs:
                                    assert hashlib.sha256((p/"assembler.Cargo.lock").read_bytes()).hexdigest()==(p/"assembler-lock.sha256").read_text().strip()
                                assert (inputs[0]/"assembler.Cargo.lock").read_bytes()==(inputs[1]/"assembler.Cargo.lock").read_bytes()
                            assert all((p/"object-origin.txt").read_text().strip()==origin for p in inputs)
                            assert (inputs[0]/"compiler-tools.sha256").read_bytes()==(inputs[1]/"compiler-tools.sha256").read_bytes()
                            assert all((inputs[i]/"main.c").read_bytes()==(refroot/str(i+1)/configs.get("cSource","multi.c")).read_bytes() for i in range(2))
                            objects=[(p/"fresh.o").read_bytes() for p in inputs]
                            assert all((p/"object-digest.txt").read_text().strip()==hashlib.sha256(objects[0]).hexdigest() for p in inputs)
                            native_objects=[m["verified"](p.parent/"main.o",p.parent/"object.sha256") for p in ns]
                            assert native_objects[0]==native_objects[1]
                            row.update(objectOrigin=origin,objectEqual=objects[0]==native_objects[0],objectSha256=hashlib.sha256(objects[0]).hexdigest())
                    if configs.get("nativeObjectInput"):
                        obj=[m["verified"](p.parent/"main.o",p.parent/"object.sha256") for p in ns]
                        assert obj[0]==obj[1]
                        if all((p.parent/"object-digest.txt").is_file() for p in ds):
                            assert all((p.parent/"object-origin.txt").read_text().strip()=="archived-native-object" for p in ds)
                            assert all((p.parent/"object-digest.txt").read_text().strip()==hashlib.sha256(obj[0]).hexdigest() for p in ds)
                        row["objectOrigin"]="archived-native-object"
                    if not all((p/"link.exit").exists() for p in ds):
                        row["status"]="missing"
                    else:
                        exits=[int((p/"link.exit").read_text()) for p in ds]
                        row["exits"]=exits
                        if exits!=[0,0]:
                            row["status"]="link-failed"
                        elif not all((p/"SHA256SUMS").exists() for p in ds):
                            row["status"]="missing-output"
                        else:
                            b,c=[m["verified"](p/leaf,p/"SHA256SUMS") for p in ds]
                            if b!=c: row["status"]="nonreproducible"
                            elif b[:4]!=native[0][:4] or len(b)<32: row["status"]="not-mach-o64"
                            else:
                                uid,_,tools,commands,_=u["info"](b)
                                if struct.unpack_from("<I",b,12)[0]!=2 or any(k=="0x1d" for k,_ in commands):
                                    row["status"]="wrong-type-or-signed"
                                elif struct.unpack_from("<I",b,4)[0]!=struct.unpack_from("<I",native[0],4)[0]:
                                    row["status"]="wrong-architecture"
                                elif configs.get("noEncryption") and any(k in ("0x21","0x2c") for k,_ in commands):
                                    row["status"]="unexpected-encryption-command"
                                elif bool(uid)==variant.endswith("no-uuid"):
                                    row["status"]="uuid-option-ignored"
                                else:
                                    result=m["compare"](native[0],b)
                                    row.update(status="compared",sizes=result["sizes"],differenceBytes=result["overlapDifferences"],
                                        sectionsChanged=result["sectionsChanged"],strictEqual=native[0]==b,buildTools=tools,
                                        byteDifferences=result["differences"] if len(result["differences"])<=128 else None,
                                        hashes=dict(native=hashlib.sha256(native[0]).hexdigest(),candidate=hashlib.sha256(b).hexdigest()))
                                    if uid is not None and tool in ("mold-arm64uuid","mold-modernuuid","mold-signeduuid","mold-kinduuid","mold-debuguuid","mold-completeuuid"):
                                        row["uuidAlgorithmVerified"]=u["recovered_uuid"](b,leaf.encode())==uid
                                        row["nativeUuidAlgorithmVerified"]=u["recovered_uuid"](native[0],leaf.encode())==u["info"](native[0])[0]
                                    if uid is not None and len(b)<32768:
                                        row["smallUuidFormula"]=any(x[2:]==("slash-leaf","prefix") for x in u["matches"](b,leaf.encode()))
                                        row["uuidVersion"]=uid[6]>>4
                                        if tool in ("mold-smalluuid","mold-legacylayout","mold-legacyimports","mold-arm64layout","mold-legacyhelper","mold-legacymulti","mold-legacytriple","mold-modernsimlayout"):
                                            row["uuidAlgorithmVerified"]=row["smallUuidFormula"] and row["uuidVersion"]==3
                    rows.append(row);print(json.dumps(row),flush=True)
Path("report").mkdir(exist_ok=True)
Path("report/non-llvm-minimal.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Original exact matches",sum(r.get("strictEqual",False) for r in rows),"of",plan["counts"]["configurations"],"planned configurations")

if plan["scope"]=="mold-holdout":
    assert len(rows)==plan["counts"]["configurations"]==4
    assert all(row.get("strictEqual",False) and (row["variant"].endswith("no-uuid") or row.get("uuidAlgorithmVerified",False)) for row in rows), "strict Mold holdout failed; see full original-output report"

if plan["scope"]=="mold-imports":
    controls=[row for row in rows if row.get("profile") in ("macos","macos-holdout")]
    assert len(controls)==8 and all(row.get("strictEqual",False) for row in controls), "native Mold exact minimal regression controls failed"

if plan["scope"]=="arm64-layout":
    assert len(rows)==8
    for row in rows:
        assert row["status"]=="compared",row
        if row["profile"]=="arm64-small":
            assert row["strictEqual"] and (row["variant"].endswith("no-uuid") or row.get("uuidAlgorithmVerified",False)),row
        elif row["variant"].endswith("no-uuid"):
            assert row["strictEqual"],row
        else:
            assert row["sizes"][0]==row["sizes"][1] and row["byteDifferences"] and all(d["region"]=="LC_UUID" for d in row["byteDifferences"]),row

if plan["scope"]=="mold-helper":
    assert len(rows)==12
    assert all(row.get("strictEqual",False) and (row["variant"].endswith("no-uuid") or row.get("uuidAlgorithmVerified",False)) for row in rows), "native Mold imported-call strict gate failed"

if plan["scope"]=="mold-multi":
    assert len(rows)==16
    controls=[r for r in rows if r.get("profile")!="macos-multi"]
    assert len(controls)==12 and all(r.get("strictEqual",False) for r in controls), "legacy Mold regression failure"
    assert all(r.get("strictEqual",False) and (r["variant"].endswith("no-uuid") or r.get("uuidAlgorithmVerified",False)) for r in rows), "two-import strict gate failed; inspect original-output report"

if plan["scope"] in ("nasm","nasm-multi","nasm-three"):
    assert len(rows)==plan["counts"]["configurations"]=={"nasm":6,"nasm-multi":8,"nasm-three":10}[plan["scope"]]
    assert all(r.get("objectOrigin")=="fresh-nasm" and r.get("strictEqual",False) and (r["variant"].endswith("no-uuid") or r.get("uuidAlgorithmVerified",False)) for r in rows), "fresh NASM plus Mold strict gate failed; inspect original-output report"

if plan["scope"] in ("cproc","cproc-simple","cproc-qbe13","cproc-rsasm","arm64-cproc","arm64-cproc12","cproc-rsasm12","arm64-qbego"):
    assert len(rows)==plan["counts"]["configurations"]==({"cproc":2,"arm64-cproc":4,"arm64-cproc12":4,"arm64-qbego":4}.get(plan["scope"],6))
    assert all(r.get("objectOrigin")==("fresh-cproc-qbego-rsasm" if plan["scope"]=="arm64-qbego" else "fresh-cproc-qbe-rsasm" if plan["scope"] in ("cproc-rsasm","arm64-cproc","cproc-rsasm12","arm64-cproc12") else "fresh-cproc-qbe-yasm") and r.get("strictEqual",False) and (r["variant"].endswith("no-uuid") or r.get("uuidAlgorithmVerified",False)) for r in rows), "fresh C compiler experiment has not reached exact equality; inspect stage and comparison evidence"

if plan["scope"] in ("arm64-rsasm","arm64-rsasm-uuid"):
    assert len(rows)==plan["counts"]["configurations"]==4
    assert all(r.get("objectOrigin")=="fresh-rsasm" and r.get("strictEqual",False) and (r["variant"].endswith("no-uuid") or r.get("uuidAlgorithmVerified",False)) for r in rows), "independent ARM64 assembly strict equality not established; inspect original comparison evidence"

if plan["scope"]=="modern-rsasm":
    assert len(rows)==plan["counts"]["configurations"]==4
    assert all(r.get("objectOrigin")=="fresh-rsasm" and r.get("strictEqual",False) for r in rows), "modern independent device/simulator assembly equality not established; inspect original comparison evidence"

if plan["scope"] in ("modern-rsasm-layout","modern-rsasm-uuid","modern-rsasm-signed-uuid","modern-rsasm-kind-uuid","modern-rsasm-debug-uuid","modern-rsasm-complete-uuid"):
    assert len(rows)==plan["counts"]["configurations"]==4
    for row in rows:
        assert row.get("objectOrigin")=="fresh-rsasm" and row.get("status")=="compared",row
        assert row["sizes"][0]==row["sizes"][1] and not row["sectionsChanged"],row
        assert row["buildTools"]==[(54321,"0.0.1")],row
        assert row["byteDifferences"] is not None,row
        regions={d["region"] for d in row["byteDifferences"]}
        assert regions <= {"LC_UUID","LC_BUILD_VERSION"},row
        assert sum(d["region"]=="LC_BUILD_VERSION" for d in row["byteDifferences"])==6,row
        if row["variant"].endswith("no-uuid"):
            assert row["differenceBytes"]==6,row
        elif row["arch"]=="x86_64" or plan["scope"] in ("modern-rsasm-uuid","modern-rsasm-signed-uuid","modern-rsasm-kind-uuid","modern-rsasm-debug-uuid","modern-rsasm-complete-uuid"):
            assert row.get("uuidAlgorithmVerified"),row
    print("Modern layout diagnostic passed; original Apple strict equality remains unqualified.")

if plan["scope"] in ("modern-rsasm-signed-uuid","modern-rsasm-kind-uuid","modern-rsasm-debug-uuid","modern-rsasm-complete-uuid"):
    def validate_signature(b,sig):
        blob=b[sig:]
        magic,length,count=struct.unpack_from(">III",blob)
        assert magic==0xfade0cc0 and 12+8*count<=length<=len(blob)
        directories=[]
        for i in range(count):
            kind,off=struct.unpack_from(">II",blob,12+8*i)
            if struct.unpack_from(">I",blob,off)[0]!=0xfade0c02: continue
            size=struct.unpack_from(">I",blob,off+4)[0]
            hash_offset=struct.unpack_from(">I",blob,off+16)[0]
            ncode,limit=struct.unpack_from(">II",blob,off+28)
            hashsize,hashtype,platform,page_exp=struct.unpack_from(">4B",blob,off+36)
            assert off+size<=length and limit==sig and 1<=page_exp<=20
            width=1<<page_exp
            assert ncode==(limit+width-1)//width and hash_offset+ncode*hashsize<=size
            algo={1:"sha1",2:"sha256",3:"sha256"}[hashtype]
            hashes=b"".join(hashlib.new(algo,b[j:min(j+width,limit)]).digest()[:hashsize] for j in range(0,limit,width))
            assert hashes==blob[off+hash_offset:off+hash_offset+ncode*hashsize]
            directories.append({"kind":kind,"pageBytes":width,"slots":ncode,"hash":algo})
        assert directories
        return directories
    extra=[]
    for arch in ("arm64","x86_64"):
        candidate_tool=plan["tools"][0]["id"]
        bases=[root/f"{artifact_prefix}-{candidate_tool}-{r}"/"modern"/arch/"asm" for r in (1,2)]
        blobs={}
        for mode in ("executable","unsigned-salt","signed","signed-salt"):
            ds=[p/mode for p in bases]
            assert all((p/"link.exit").read_text().strip()=="0" for p in ds)
            values=[m["verified"](p/"minimal",p/"SHA256SUMS") for p in ds]
            assert values[0]==values[1]
            b=values[0];uid,off,tools,commands,sig=u["info"](b)
            assert tools==[(54321,"0.0.1")]
            salt=b"uuid-control-A" if mode.endswith("salt") else b""
            if mode!="executable": assert all((p/"salt.txt").read_text().strip().encode()==salt for p in ds)
            signed=mode.startswith("signed")
            assert (sig<len(b))==signed
            assert u["recovered_uuid"](b,b"minimal",salt,allow_signed=signed)==uid
            row={"arch":arch,"mode":mode,"bytes":len(b),"uuidVerified":True,"signed":signed,"signatureDirectories":validate_signature(b,sig) if signed else []}
            extra.append(row);print(json.dumps(row),flush=True)
            blobs[mode]=b
        for normal,salted in (("executable","unsigned-salt"),("signed","signed-salt")):
            a,b=blobs[normal],blobs[salted]
            uid,off,_,_,sig=u["info"](a);uid2,off2,_,_,sig2=u["info"](b)
            assert uid!=uid2 and off==off2 and sig==sig2
            assert a[:off]+a[off+16:sig]==b[:off]+b[off+16:sig]
    assert len(extra)==8
    Path("report/uuid-signed-salt.json").write_text(json.dumps(extra,indent=2)+"\n")
    print("All eight independent signed/salted/default candidate configurations verified; no strict signed Apple parity claim.")

if plan["scope"] in ("modern-rsasm-kind-uuid","modern-rsasm-debug-uuid","modern-rsasm-complete-uuid"):
    extra=[]
    for arch in ("arm64","x86_64"):
        bases=[root/f"{artifact_prefix}-{plan['tools'][0]['id']}-{r}"/"modern"/arch/"asm" for r in (1,2)]
        for image,ftype,leaf in (("dylib",6,b"libuuid-fixture.dylib"),("bundle",8,b"minimal")):
            for mode in ("unsigned","signed"):
                ds=[p/f"{image}-{mode}" for p in bases]
                assert all((p/"link.exit").read_text().strip()=="0" for p in ds)
                values=[m["verified"](p/"minimal",p/"SHA256SUMS") for p in ds]
                assert values[0]==values[1]
                b=values[0];uid,off,tools,commands,sig=u["info"](b)
                assert struct.unpack_from("<I",b,12)[0]==ftype and tools==[(54321,"0.0.1")]
                signed=mode=="signed"
                assert (sig<len(b))==signed
                assert u["recovered_uuid"](b,leaf,allow_signed=signed)==uid
                row={"arch":arch,"kind":image,"mode":mode,"bytes":len(b),"uuidVerified":True,"signatureDirectories":validate_signature(b,sig) if signed else []}
                extra.append(row);print(json.dumps(row),flush=True)
    assert len(extra)==8
    Path("report/uuid-output-kinds.json").write_text(json.dumps(extra,indent=2)+"\n")
    print("All eight independent non-debug dylib/bundle candidate configurations verified.")

if plan["scope"] in ("modern-rsasm-debug-uuid","modern-rsasm-complete-uuid"):
    predict=runpy.run_path("scripts/verify-debug-uuid-rule.py")["predict"]
    extra=[]
    for arch,lane in (("arm64","arm64-ios"),("x86_64","x86_64-ios-simulator")):
        for size in (0,49152):
            bases=[root/f"{artifact_prefix}-{plan['tools'][0]['id']}-{r}"/"modern"/arch/"asm"/f"debug-size{size}" for r in (1,2)]
            for r,base in enumerate(bases,1):
                native=Path(f"debug-native/{r}/{lane}/size{size}")
                for name in ("debug.o","helper-debug.o"):
                    manifest={name:digest for digest,name in (line.split() for line in (native/"inputs.sha256").read_text().splitlines())}
                    original=(native/name).read_bytes()
                    assert hashlib.sha256(original).hexdigest()==manifest[name]
                    assert (base/name).read_bytes()==original,name
                assert (base/"inputs.sha256").read_bytes()==(bases[0]/"inputs.sha256").read_bytes()
            for image,ftype in (("executable",2),("dylib",6),("bundle",8)):
                for mode in ("unsigned","signed"):
                    ds=[p/f"{image}-{mode}" for p in bases]
                    assert all((p/"link.exit").read_text().strip()=="0" for p in ds)
                    values=[m["verified"](p/"fixture",p/"SHA256SUMS") for p in ds]
                    assert values[0]==values[1]
                    b=values[0];uid,off,tools,commands,sig=u["info"](b)
                    signed=mode=="signed"
                    assert struct.unpack_from("<I",b,12)[0]==ftype and tools==[(54321,"0.0.1")]
                    assert (sig<len(b))==signed
                    prediction=predict(b,b"fixture",allow_signed=signed)
                    row=dict(arch=arch,size=size,kind=image,mode=mode,objectOrigin="archived-native-debug-objects",**prediction)
                    row["signatureDirectories"]=validate_signature(b,sig) if signed else []
                    extra.append(row);print(json.dumps(row),flush=True)
    assert len(extra)==24
    Path("report/uuid-debug-candidate.json").write_text(json.dumps(extra,indent=2)+"\n")
    assert all(r["uuidMatches"] and r["stabs"]>0 and len(r["osoValues"])>=2 for r in extra)
    print("All 24 independent debug UUID relinks verified; original Apple binary equality not asserted.")

if plan["scope"]=="modern-rsasm-complete-uuid":
    extra=[]
    for r in (1,2):
        p=root/f"{artifact_prefix}-mold-completeuuid-{r}"/"uuid-source-parity.sha256"
        assert len({line.split()[0] for line in p.read_text().splitlines()})==1
    for arch,lane in (("arm64","arm64-ios"),("x86_64","x86_64-ios-simulator")):
        for size in (2097152,8388608,16777216):
            bases=[root/f"{artifact_prefix}-mold-completeuuid-{r}"/"modern"/arch/"asm"/f"large-size{size}" for r in (1,2)]
            for r,base in enumerate(bases,1):
                native=Path(f"multimeg-native/{r}/{lane}/size{size}")
                original=m["verified"](native/"main.o",native/"object.sha256")
                assert m["verified"](base/"main.o",base/"object.sha256")==original
            for mode in ("unsigned","signed"):
                ds=[p/mode for p in bases]
                assert all((p/"link.exit").read_text().strip()=="0" for p in ds)
                values=[m["verified"](p/"fixture",p/"SHA256SUMS") for p in ds]
                assert values[0]==values[1]
                b=values[0];uid,off,tools,commands,sig=u["info"](b)
                signed=mode=="signed"
                assert tools==[(54321,"0.0.1")] and (sig<len(b))==signed
                assert u["recovered_uuid"](b,b"fixture",allow_signed=signed)==uid
                row={"arch":arch,"size":size,"mode":mode,"bytes":len(b),"uuidVerified":True,"objectOrigin":"archived-native-object","signatureDirectories":validate_signature(b,sig) if signed else []}
                extra.append(row);print(json.dumps(row),flush=True)
    assert len(extra)==12
    Path("report/uuid-multimeg-candidate.json").write_text(json.dumps(extra,indent=2)+"\n")
    print("All 12 multimegabyte independent UUID relinks verified.")
