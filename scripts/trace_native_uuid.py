"""LLDB command for observing digest input lengths and hashes in a native link.

The executable is not patched. Only derived hashes of bounded buffers from
our fixture link are recorded; small digest-merge inputs are recorded only
when the stack is inside the UUID routine. No proprietary binary is saved.
"""
import hashlib,json,os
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
    # The entry symbol gives the output span base/size; imported calls may
    # only resolve when the system dylibs are loaded.
    for row in json.loads(Path("evidence/ranges.json").read_text()):
        if row["name"].startswith("__ZNK2ld17LayoutLinkedImage") and "updateContentUUID" in row["name"]:
            bp=target.BreakpointCreateByAddress(row["start"])
            bps[bp.GetID()]="entry"
    for symbol,label in (("CCDigest","leaf"),("ccdigest_update","update")):
        bp=target.BreakpointCreateByName(symbol)
        bps[bp.GetID()]=label
    print("Breakpoint IDs",bps)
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
            label=next((bps[i] for i in ids if i in bps),None)
            if not label: continue
            f=thread.GetFrameAtIndex(0)
            def reg(name): return f.FindRegister(name).GetValueAsUnsigned()
            stack=[thread.GetFrameAtIndex(i).GetFunctionName() or "" for i in range(min(thread.GetNumFrames(),20))]
            if label=="entry":
                span=(reg("x1"),reg("x2"))
                events.append({"kind":"entry","spanBytes":span[1]})
                continue
            if not any("updateContentUUID" in x or "getUUIDContentRegions" in x for x in stack): continue
            length=reg("x2")
            ptr=reg("x1" if label=="leaf" else "x3")
            if length>8*1024*1024: continue
            err=lldb.SBError()
            data=process.ReadMemory(ptr,length,err) if length else b""
            row={"kind":label,"length":length,"readError":str(err) if err.Fail() else None}
            if span and span[0]<=ptr<=span[0]+span[1]:
                row["offset"]=ptr-span[0]
            if not err.Fail() and data is not None and len(data)==length:
                row["sha256"]=hashlib.sha256(data).hexdigest()
                # Only the merge input (not leaf input executable bytes).
                if label=="update" and length<=256: row["mergeHex"]=data.hex()
            events.append(row)
        process.Continue()
    if stops>=5000 and process.GetState()==lldb.eStateStopped:
        process.Kill()
    save()
    print("UUID trace events",json.dumps(events),flush=True)
    print("Debugger final state",process.GetState(),"stops",stops,flush=True)

def __lldb_init_module(debugger,internal_dict):
    debugger.HandleCommand("command script add -f trace_native_uuid.observe uuid-observe")
