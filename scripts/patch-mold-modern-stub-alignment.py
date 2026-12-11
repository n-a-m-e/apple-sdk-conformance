"""Opt-in x86_64 non-lazy stub alignment probe on the pinned native Rust linker."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/chunks/stubs.rs"
s=p.read_text()
old="    ctx.stubs.hdr.reserved2 = E::STUB_SIZE as u32;"
new="""    // x86_64 six-byte stubs need only two-byte alignment with chained fixups.
    if E::CPUTYPE == CPU_TYPE_X86_64 && !ctx.args.lazy_binding {
        ctx.stubs.hdr.p2align = 1;
    }
    ctx.stubs.hdr.reserved2 = E::STUB_SIZE as u32;"""
assert s.count(old)==1
p.write_text(s.replace(old,new))
