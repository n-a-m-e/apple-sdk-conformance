"""Test observed eight-byte excess reservation for modern x86_64 iOS simulator.
Do not alter the linker identity or the generated executable after linking.
Scope to unsigned, dynamic, one-library executable with chained fixups.
"""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/chunks/mod.rs"
s=p.read_text()
old="    pad + 32 + 8 * ctx.dylibs.len() as u64 + simulator"
new="""    if E::CPUTYPE == CPU_TYPE_X86_64
        && ctx.args.platform == PLATFORM_IOSSIMULATOR
        && ctx.args.platform_minos >= 0x00110000
        && ctx.args.output_type == MH_EXECUTE
        && ctx.args.fixup_chains
        && !ctx.args.adhoc_codesign
        && !ctx.args.without_dyld()
        && !ctx.args.headerpad_max_install_names
        && ctx.dylibs.len() == 1
    {
        return pad + 32 + simulator;
    }
    pad + 32 + 8 * ctx.dylibs.len() as u64 + simulator"""
assert s.count(old)==1
p.write_text(s.replace(old,new,1))
