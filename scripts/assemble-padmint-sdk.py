"""Invoke PadMint's existing assembler; optional explicit repaired-header diagnostic."""
import sys,json
from pathlib import Path
from padmint import ios_module, tools
from padmint.manifest import host_id

assert len(sys.argv) in (2,4)
host=host_id()
tools.install(["libcxx","cmake","ninja"],host,any_host=True)
env=tools.environment(["libcxx","cmake","ninja"],host,any_host=True)
roots=ios_module.source_roots(env)
if len(sys.argv)==4:
    original=ios_module.HEADERS
    full=Path(sys.argv[3])
    assert (full/"bsd/sys/cdefs.h").read_bytes()==(roots["xnu"]/"bsd/sys/cdefs.h").read_bytes()
    roots["xnu"]=full
    extra=(("xnu","bsd/sys","sys","unistd.h select.h _select.h"),
           ("xnu","libsyscall/wrappers","","gethostuuid.h"),
           ("xnu","bsd/uuid","uuid","uuid.h"))
    assert all((roots[name]/folder/file).is_file() for name,folder,dest,files in extra for file in files.split())
    ios_module.HEADERS=original+extra
ios_module.assemble(Path(sys.argv[1]),roots)
if len(sys.argv)==4:
    Path(sys.argv[2],"header-manifest-extension.json").write_text(json.dumps(extra)+"\n")
