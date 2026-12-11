"""Correct observed 24-byte reservation excess in unsigned ARM64 iOS11 control.
Keep normal device encryption and all other profiles unchanged.
"""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/chunks/mod.rs"
s=p.read_text()
old="    pad + 32 + 8 * ctx.dylibs.len() as u64 + simulator"
new="""    if E::CPUTYPE == CPU_TYPE_ARM64
        && ctx.args.platform == PLATFORM_IOS
        && ctx.args.platform_minos != 0
        && ctx.args.platform_minos < 0x000c0000
        && ctx.args.output_type == MH_EXECUTE
        && !ctx.args.encryptable
        && !ctx.args.adhoc_codesign
        && !ctx.args.without_dyld()
        && !ctx.args.headerpad_max_install_names
    {
        return pad + 16;
    }
    pad + 32 + 8 * ctx.dylibs.len() as u64 + simulator"""
assert s.count(old)==1
p.write_text(s.replace(old,new,1))
