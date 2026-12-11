"""LLDB command for observing digest input lengths and hashes in a native link.

The executable is not patched. Only derived hashes of bounded buffers from
our fixture link are recorded; small digest-merge inputs are recorded only
when the stack is inside the UUID routine. No proprietary binary is saved.
"""
import hashlib,json,os,re
from pathlib import Path
import lldb

def observe(debugger,command,result,internal_dict):
    spec=json.loads(os.environ["UUID_TRACE_SPEC"])
    out=Path(spec["output"])
    debugger.SetAsync(False)
    debugger.HandleCommand("settings set target.disable-aslr false")
    target=debugger.CreateTarget(spec["linker"])
    if not target.IsValid():
        result.SetError("Unable to create native target"); return
    triple=target.GetTriple()
    print("Native debugger target",triple)
    if not triple.startswith(("arm64","aarch64")):
        result.SetError("Only ARM64 host register observation implemented"); return
    bps={}
    # File addresses must be resolved in the target before ASLR relocation.
    # Break at the actual caller sites, including the parallel worker whose
    # stack may not contain the parent updateContentUUID frame.
    def add(address,label):
        addr=target.ResolveFileAddress(address)
        if not addr.IsValid():
            print("Unresolved file address",hex(address),label); return
        bp=target.BreakpointCreateBySBAddress(addr)
        bps[bp.GetID()]=(label,address)
    for row in json.loads(Path("evidence/ranges.json").read_text()):
        if row["name"].startswith("__ZNK2ld17LayoutLinkedImage") and "updateContentUUID" in row["name"]:
            add(row["start"],"entry")
    for path in sorted(Path("evidence").glob("function-*.txt")):
        for line in path.read_text().splitlines():
            match=re.search(r"\[(0x[0-9a-fA-F]+)\].*?\bbl\s+.*?symbol stub for:\s*([A-Za-z_0-9]+)",line)
            if not match: continue
            name=match[2].lstrip("_")
            label={"CCDigest":"leaf","ccdigest_update":"update","ccdigest":"direct"}.get(name)
            if label: add(int(match[1],16),label)
    if spec.get("globalLeaf"):
        bp=target.BreakpointCreateByName("CCDigest")
        bps[bp.GetID()]=("global-leaf",0)
    print("Caller breakpoint IDs",bps)
    if not any(label=="leaf" for label,_ in bps.values()):
        result.SetError("No native digest callsites resolved"); return
    launch=lldb.SBLaunchInfo(spec["args"])
    launch.SetWorkingDirectory(os.getcwd())
    launch.SetEnvironmentEntries([f"{k}={v}" for k,v in os.environ.items() if k!="RC_UUID_SALT"],True)
    error=lldb.SBError()
    process=target.Launch(launch,error)
    events=[]; span=None; stops=0
    def save():
        (out/"trace.json").write_text(json.dumps({"triple":triple,"launchError":str(error),"stops":stops,"events":events,"state":str(process.GetState()) if process.IsValid() else "invalid"},indent=2)+"\n")
    if error.Fail() or not process.IsValid():
        save();print("Debugger launch unavailable:",error);return
    while process.GetState()==lldb.eStateStopped and stops<5000:
        stops+=1
        for thread in process:
            if thread.GetStopReason()!=lldb.eStopReasonBreakpoint: continue
            ids=[thread.GetStopReasonDataAtIndex(i) for i in range(0,thread.GetStopReasonDataCount(),2)]
            selected=next((bps[i] for i in ids if i in bps),None)
            if not selected: continue
            label,site=selected
            f=thread.GetFrameAtIndex(0)
            def reg(name): return f.FindRegister(name).GetValueAsUnsigned()
            stack=[thread.GetFrameAtIndex(i).GetFunctionName() or "" for i in range(min(thread.GetNumFrames(),20))]
            if label=="entry":
                span=(reg("x1"),reg("x2"))
                events.append({"kind":"entry","spanBytes":span[1],"site":hex(site)})
                continue
            length=reg("x1" if label=="direct" else "x2")
            ptr=reg("x2" if label=="direct" else "x1" if label in ("leaf","global-leaf") else "x3")
            if label=="global-leaf":
                inside=span and span[0]<=ptr and ptr+length<=span[0]+span[1]
                if not inside and not any("updateContentUUID" in x or "getUUIDContentRegions" in x for x in stack): continue
            if length>8*1024*1024: continue
            err=lldb.SBError()
            data=process.ReadMemory(ptr,length,err) if length else b""
            row={"kind":label,"site":hex(site),"length":length,"readError":str(err) if err.Fail() else None}
            if span and span[0]<=ptr<=span[0]+span[1] and ptr+length<=span[0]+span[1]:
                row["offset"]=ptr-span[0]
            if not err.Fail() and data is not None and len(data)==length:
                row["sha256"]=hashlib.sha256(data).hexdigest()
                # Only the merge input (not leaf input executable bytes).
                if label=="update" and length<=4096: row["mergeHex"]=data.hex()
                if spec.get("globalLeaf") and label in ("leaf","global-leaf") and "offset" not in row and length<=4096 and length%32==0:
                    row["digestBufferHex"]=data.hex()
            events.append(row)
        process.Continue()
    if stops>=5000 and process.GetState()==lldb.eStateStopped:
        process.Kill()
    save()
    print("UUID trace events",json.dumps(events),flush=True)
    print("Debugger final state",process.GetState(),"stops",stops,flush=True)

def __lldb_init_module(debugger,internal_dict):
    debugger.HandleCommand("command script add -f trace_native_uuid.observe uuid-observe")
