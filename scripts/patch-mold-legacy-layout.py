"""Experimental legacy x86_64 macOS reservation correction in Mold.
The observed original minimal header gap is 24 bytes too large. Test the
native legacy reservation floor rather than modifying generated files.
"""
from pathlib import Path
import sys

p=Path(sys.argv[1])/"macho/chunks/mod.rs"
s=p.read_text()
old="    pad + 32 + 8 * ctx.dylibs.len() as u64 + simulator"
new="""    if E::CPUTYPE == CPU_TYPE_X86_64
        && ctx.args.platform == PLATFORM_MACOS
        && ctx.args.platform_minos != 0
        && ctx.args.platform_minos < 0x000a0e00
        && ctx.args.output_type == MH_EXECUTE
        && !ctx.args.without_dyld()
        && !ctx.args.headerpad_max_install_names
    {
        // Legacy native minimum reservation observed in independent fixtures.
        return pad + 16;
    }
    pad + 32 + 8 * ctx.dylibs.len() as u64 + simulator"""
assert s.count(old)==1
p.write_text(s.replace(old,new,1))
