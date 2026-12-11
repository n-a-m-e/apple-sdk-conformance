"""Bounded source/documentation audit of every GitHub pin in the SDK/linker registries.
Record gaps explicitly. Fetch only public source metadata and selected text; no SDK binaries.
"""
import concurrent.futures,json,re,subprocess,os
from pathlib import Path
registry={}
for name in ("sdks.nix","handmade-c-alternative-linkers.nix","handmade-c-toolchains.nix"):
    for owner,repo,ref in re.findall(r"github:([\w.-]+)/([\w.-]+)/([0-9a-f]{40})",Path(name).read_text()):
        registry.setdefault((owner,repo,ref),set()).add(name)
# Public classic and compiler implementations behind the Nix package pins.
for key in [("apple-oss-distributions","ld64","ld64-957.1"),("apple-oss-distributions","ld64","ld64-956.6"),("TinyCC","tinycc","79ba990875c3c316f8cd06672896063e38f40887")]:
    registry.setdefault(key,set()).add("explicit-source-control")
def api(path,raw=False):
    args=["gh","api",path]
    if raw: args+=["-H","Accept: application/vnd.github.raw+json"]
    return subprocess.check_output(args,text=True,stderr=subprocess.PIPE,timeout=45)
pattern=re.compile(r"(?i)LC_UUID|compute(?:Content)?UUID|compute_uuid|writeUuid|write_uuid|uuid.{0,60}(?:hash|digest|parallel|sha256|md5|thread|reproduc)|(?:hash|digest|sha256|md5|parallel|thread).{0,60}uuid")
metadata=os.environ.get("UPSTREAM_AUDIT_KIND")=="build-tool"
if metadata:
    pattern=re.compile(r"(?i)LC_BUILD_VERSION|build_tool_version|TOOL_LD(?:D)?\b|\bntools\b|LD_FORCE_LEGACY_VERSION_LOAD_CMDS|(?:no|omit|strip|remove|force)[_-](?:build[_-])?(?:tool|linker|version)[_-]?(?:version|load_command|metadata|id)?|(?:set|add)[_-]build[_-]tool")
# Force known linker implementation paths even when a recursive tree is truncated.
known={
    "apple-oss-distributions/ld64":["src/ld/OutputFile.cpp","src/ld/Options.cpp","doc/man/man1/ld-classic.1"],
    "llvm/llvm-project":["lld/MachO/Writer.cpp","lld/MachO/Driver.cpp"],
    "TinyCC/tinycc":["tccmacho.c"],
    "ziglang/zig":["src/link/MachO/uuid.zig","src/link/MachO/hasher.zig"],
}
registry.setdefault(("vertex-language","vcc","efd83d6cd1be"),set()).add("explicit-source-control")
if metadata:
    known.update({
        "apple-oss-distributions/ld64":["src/ld/Options.cpp","src/ld/Options.h","src/ld/HeaderAndLoadCommands.hpp","src/ld/Resolver.cpp","doc/man/man1/ld-classic.1"],
        "llvm/llvm-project":["lld/MachO/Writer.cpp","lld/MachO/Driver.cpp","lld/MachO/Options.td"],
        "rui314/mold-macho":["macho/chunks/mod.rs","macho/cmdline.rs","macho/relocatable.rs","macho/macho_consts.rs"],
        "ziglang/zig":["src/link/MachO.zig","src/link/MachO/load_commands.zig"],
        "KarpelesLab/qld":["src/macho/write.rs","src/macho/config.rs"],
        "bluewhalesystems/sold":["macho/output-chunks.cc","macho/cmdline.cc"],
        "danielchristiancazares/forged":["macho/output-chunks.cc","macho/cmdline.cc"],
        "wild-linker/wild":["libwild/src/macho_writer.rs"],
        "17robots/dyn":["src/link_macho.c"],
        "rovelstars/rasmalai":["compiler/linker/src/macho.rs"],
        "minicompiler/mc":["docs/macho-notes.md"],
        "Luukdegram/zld":["src/MachO/load_commands.zig"],
        "Rexicon226/zld":["src/MachO/load_commands.zig"],
        "ellacrity/zelda":["src/MachO/load_commands.zig"],
        "moosichu/zld":["src/MachO.zig"],
    })
def audit(key):
    owner,repo,ref=key; base=f"repos/{owner}/{repo}"
    row={"repository":f"{owner}/{repo}","ref":ref,"registries":sorted(registry[key]),"files":[],"matches":[],"errors":[]}
    try:
        tree=json.loads(api(f"{base}/git/trees/{ref}?recursive=1"))
    except Exception as e:
        row["errors"].append("tree: "+str(e)); return row
    row["truncated"]=bool(tree.get("truncated"))
    candidates=[]
    for f in tree.get("tree",[]):
        path=f["path"]; low=path.lower(); leaf=low.rsplit("/",1)[-1]
        if f["type"]!="blob" or f.get("size",0)>1500000: continue
        if not re.search(r"\.(rs|zig|cpp|cc|c|h|go|md|rst|txt|nix|1)$",low): continue
        score=0
        if re.search(r"uuid|build[_-]?id",leaf): score+=12
        if metadata and re.search(r"load.?command|header|cmdline|options|build.?version|macho",leaf): score+=9
        if re.search(r"macho|mach-o|mach_o|ld64|ld-prime",low): score+=5
        if re.search(r"writer|outputfile|passes|linker|link\.zig",leaf): score+=5
        if leaf.startswith("readme") and "/" not in path: score+=9
        if re.search(r"(^|/)doc(s|umentation)?/",low) and ("link" in leaf or "reproduc" in leaf): score+=7
        if re.search(r"(^|/)(test|tests|vendor|third_party)/",low): score-=6
        if ("handmade-c-alternative-linkers.nix" in registry[key] or "explicit-source-control" in registry[key]) and score>=5: candidates.append((-score,path))
        elif score>=8: candidates.append((-score,path))
    candidates.extend((-100,path) for path in known.get(row["repository"],[]))
    if metadata and row["repository"]=="rui314/mold":
        candidates.append((-100,"macho/output-chunks.cc" if ref=="bd584ac05eb58c518cbf0551cfae6ae9c4cd9565" else "macho/chunks/mod.rs"))
    candidates=sorted({path:min(score for score,p in candidates if p==path) for _,path in candidates}.items(),key=lambda x:(x[1],x[0]))
    candidates=[(score,path) for path,score in candidates]
    row["candidateFiles"]=len(candidates)
    limit=18 if "handmade-c-alternative-linkers.nix" in registry[key] or "explicit-source-control" in registry[key] else 6
    for _,path in sorted(candidates)[:limit]:
        try:
            body=api(f"{base}/contents/{path}?ref={ref}",True)
        except Exception as e:
            row["errors"].append(path+": "+str(e)); continue
        row["files"].append(path)
        for i,line in enumerate(body.splitlines(),1):
            if pattern.search(line):
                row["matches"].append({"path":path,"line":i,"text":line.strip()[:400], **({"context":"\n".join(body.splitlines()[max(0,i-4):i+5])[:1800]} if metadata else {})})
                if len(row["matches"])>=100: break
        if len(row["matches"])>=100: break
    return row
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
    rows=list(pool.map(audit,sorted(registry)))
Path("report").mkdir(exist_ok=True)
Path("report/upstream-build-tool-audit.json" if metadata else "report/upstream-uuid-audit.json").write_text(json.dumps(rows,indent=2)+"\n")
for row in rows:
    print(json.dumps({k:row[k] for k in ("repository","ref","files","errors")} | {"matches":len(row["matches"]),"truncated":row.get("truncated")}),flush=True)
    for hit in row["matches"][:(12 if metadata else 4)]: print(" ",hit["path"],hit["line"],hit["text"])
print("Pinned sources audited",len(rows),"with matches",sum(bool(r["matches"]) for r in rows),"with retrieval errors",sum(bool(r["errors"]) for r in rows))
