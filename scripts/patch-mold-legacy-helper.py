"""Single lazy-stub legacy x86 control: omit unused final two padding bytes.
Original comparison shows the only unequal non-UUID byte is section size.
Do not generalize to multiple lazy entries until independently tested.
"""
from pathlib import Path
import sys
root=Path(sys.argv[1])/"macho"
profile="""E::CPUTYPE == CPU_TYPE_X86_64
        && ctx.args.platform == PLATFORM_MACOS
        && ctx.args.platform_minos != 0
        && ctx.args.platform_minos < 0x000a0e00
        && ctx.args.output_type == MH_EXECUTE
        && !ctx.args.legacy_linkedit
        && !ctx.args.fixup_chains
        && ctx.stubs.lazy.len() == 1"""
p=root/"chunks/stub_helper.rs"
s=p.read_text()
old="""    ctx.stub_helper.hdr.size =
        header_size(ctx) + ctx.stubs.lazy.len() as u64 * E::STUB_HELPER_ENTRY_SIZE;"""
new=old+"\n    if "+profile+" {\n        ctx.stub_helper.hdr.size -= 2;\n    }"
assert s.count(old)==1
p.write_text(s.replace(old,new,1))
p=root/"arch/x86_64.rs"
s=p.read_text()
old="            buf[off + 10..off + 12].fill(0);"
new="""            // The final entry can omit its two trailing alignment bytes.
            // Never write beyond the actual section size.
            let end = (off + 12).min(buf.len());
            buf[off + 10..end].fill(0);"""
assert s.count(old)==1
p.write_text(s.replace(old,new,1))
