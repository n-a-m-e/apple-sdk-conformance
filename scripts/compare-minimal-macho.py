"""Compare intact minimal Mach-O outputs and report failure/metadata regions."""
import json,runpy,hashlib,os,struct
from pathlib import Path
from collections import Counter
m=runpy.run_path(str(Path(__file__).with_name("inspect-fresh-modern-regions.py")))
u=runpy.run_path(str(Path(__file__).with_name("handmade-mold-uuid.py")))
compare,verified=m["compare"],m["verified"]
root=Path("inputs")
leaf="imported" if os.environ.get("MINIMAL_IMPORT_HOLDOUT")=="1" else "holdout" if os.environ.get("MINIMAL_HOLDOUT")=="1" else "minimal"
groups={mode:[root/f"minimal-macho-{mode}-{r}" for r in (1,2)] for mode in ("native","linux")}
for name in ("minimal.c","arm64.s","x86_64.s"):
    assert len({(p/name).read_bytes() for pair in groups.values() for p in pair})==1
macos=os.environ.get("MINIMAL_MACOS_LEGACY")=="1"
binder=os.environ.get("MINIMAL_LEGACY_BINDER")=="1"
size_control=os.environ.get("MINIMAL_NO_ENCRYPTION_CONTROL")=="1"
legacy=os.environ.get("MINIMAL_LEGACY")=="1" or macos
variants=("executable","executable-no-uuid") if legacy else ("executable","executable-no-uuid","dylib","dylib-no-uuid","dylib-system","dylib-system-no-uuid","relocatable")
rows=[]
for arch in (("x86_64",) if macos else ("arm64",) if binder or size_control else ("arm64","x86_64")):
    assert len({(p/arch/"profile.txt").read_bytes() for pair in groups.values() for p in pair})==1
    for mode,paths in groups.items():
        for name in ("compiler.txt",):
            assert (paths[0]/arch/name).read_bytes()==(paths[1]/arch/name).read_bytes(),(mode,arch,name)
    stubs=[]
    for p in groups["linux"]:
        d=p/arch
        expected={name:digest for digest,name in (line.split() for line in (d/"stub.sha256").read_text().splitlines())}
        assert set(expected)=={"original.tbd","library/libSystem.tbd"}
        for name,digest in expected.items():
            assert hashlib.sha256((d/name).read_bytes()).hexdigest()==digest,(arch,name)
        stubs.append(expected)
    assert stubs[0]==stubs[1],(arch,"stub inputs")
    for kind in ("asm","c"):
        objs={}
        for mode,paths in groups.items():
            dirs=[p/arch/kind for p in paths]
            pair=[verified(d/"main.o",d/"object.sha256") for d in dirs]
            assert pair[0]==pair[1],(mode,arch,kind)
            objs[mode]=pair[0]
        for variant in variants:
            row=dict(arch=arch,source=kind,variant=variant,objectEqual=objs["native"]==objs["linux"])
            outputs={}
            for mode,paths in groups.items():
                dirs=[p/arch/kind/variant for p in paths]
                exits=[int((d/"link.exit").read_text()) for d in dirs]
                assert exits[0]==exits[1],(arch,kind,variant,mode,exits)
                row[mode+"Exit"]=exits[0]
                if exits[0]==0:
                    pair=[verified(d/leaf,d/"SHA256SUMS") for d in dirs]
                    assert pair[0]==pair[1],(arch,kind,variant,mode)
                    outputs[mode]=pair[0]
                    row[mode+"FileType"]=struct.unpack_from("<I",pair[0],12)[0]
            if len(outputs)==2:
                a,b=outputs["native"],outputs["linux"]
                result=compare(a,b)
                row["nativeVersionCommands"]=u["info"](a)[3]
                row["linuxVersionCommands"]=u["info"](b)[3]
                row["nativeBuildTools"]=u["info"](a)[2]
                row["linuxBuildTools"]=u["info"](b)[2]
                row["sha256"]={side:hashlib.sha256(data).hexdigest() for side,data in outputs.items()}
                row["uuid"]={side:(u["info"](data)[0] or b"").hex() for side,data in outputs.items()}
                if variant.startswith("executable") or variant.startswith("dylib-system"):
                    assert all(bool(value)!=variant.endswith("no-uuid") for value in row["uuid"].values()),row
                expectedType=1 if variant=="relocatable" else 6 if variant.startswith("dylib") else 2
                row["fileTypeConformant"]=row["nativeFileType"]==row["linuxFileType"]==expectedType
                row.update(sizes=result["sizes"],differenceBytes=result["overlapDifferences"],
                    regions=dict(Counter(x["region"] for x in result["differences"])),
                    sectionsChanged=result["sectionsChanged"],strictEqual=a==b and row["fileTypeConformant"])
                if not variant.endswith("no-uuid"):
                    row["nativeUUIDHypotheses"]=u["matches"](a,leaf.encode())
                    if size_control:
                        row["linuxUUIDHypotheses"]=u["matches"](b,leaf.encode())
                if leaf=="imported":
                    row["importPresent"]=all(b"_getpid"+bytes([0]) in data for data in outputs.values())
                if size_control:
                    assert all(cmd not in ("0x21","0x2c") for data in (a,b) for cmd,_ in u["info"](data)[3])
                if os.environ.get("EXPECT_SMALL_UUID")=="1" and (arch=="x86_64" and (not macos or os.environ.get("EXPECT_MACOS_UUID")=="1") or size_control and os.environ.get("EXPECT_ARM64_UUID")=="1") and variant=="executable" and len(b)<32768:
                    assert ("slash-leaf","prefix") in {tuple(x[2:]) for x in u["matches"](b,leaf.encode())}, "new linker did not produce the expected content UUID"
                    if not legacy:
                        assert u["info"](a)[2]!=u["info"](b)[2], "native and Linux tool identity must remain distinct"
                        assert not row["strictEqual"]
                        assert set(row["regions"])=={"LC_UUID","LC_BUILD_VERSION"}
                    row["contentUuidVerified"]=True
            rows.append(row)
            print(json.dumps(row),flush=True)
assert len(rows)==(4 if macos or binder or size_control else 8 if legacy else 28)
Path("report").mkdir(exist_ok=True)
Path("report/minimal-macho.json").write_text(json.dumps(rows,indent=2)+"\n")
print("Original exact matches:",sum(r.get("strictEqual",False) for r in rows),"of",len(rows))
print("Strict comparison is per original fixture; no application qualification implied.")
if (macos and os.environ.get("EXPECT_MACOS_UUID")=="1") or (size_control and os.environ.get("EXPECT_ARM64_UUID")=="1"):
    assert all(r.get("strictEqual",False) and r["objectEqual"] and r.get("importPresent",True) for r in rows), "legacy strict gate failed; see complete original-output report"
