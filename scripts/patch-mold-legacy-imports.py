"""Scoped native Rust legacy macOS import serialization experiment.
Derive placement and string offsets in the linker, not in generated binaries.
"""
from pathlib import Path
import sys
root=Path(sys.argv[1])/"macho"
profile="""E::CPUTYPE == CPU_TYPE_X86_64
        && ctx.args.platform == PLATFORM_MACOS
        && ctx.args.platform_minos != 0
        && ctx.args.platform_minos < 0x000a0e00
        && ctx.args.output_type == MH_EXECUTE
        && !ctx.args.fixup_chains
        && ctx.args.lazy_binding"""
def replace(path,old,new):
    p=root/path
    s=p.read_text()
    assert s.count(old)==1,(path,old)
    p.write_text(s.replace(old,new,1))
# Legacy x86 stubs use byte alignment. Respect later explicit -sectalign.
replace("chunks/stubs.rs",
    "pub fn update_shdr<E: Target>(ctx: &mut Context<E>) {",
    "pub fn update_shdr<E: Target>(ctx: &mut Context<E>) {\n    if "+profile+" {\n        ctx.stubs.hdr.p2align = 0;\n    }")
# Lay GOT before lazy pointers inside __DATA. Indirect table and dyld
# streams are derived from actual chunk order and addresses by Mold.
replace("passes.rs",
    "fn section_rank<E: Target>(ctx: &Context<E>, id: ChunkId) -> u32 {\n    let hdr = ctx.chunk_header(id);",
    "fn section_rank<E: Target>(ctx: &Context<E>, id: ChunkId) -> u32 {\n    let hdr = ctx.chunk_header(id);\n    if "+profile+" && id == ChunkId::Got && hdr.segname == b\"__DATA\" {\n        return 2;\n    }")
# Keep symbol indices and name/entry associations; allocate disjoint
# string ranges with the synthetic private word's name last.
replace("chunks/symtab.rs",
    "    let strtab_end = layout_strings(&mut data.entries, &names);\n    data.names = names;",
    """    let strtab_end = if """+profile+"""
        && ctx.extra_local_syms.iter().any(|(name, _)| *name == b"__dyld_private")
    {
        let mut off = 2u32;
        let ordinary = (0..names.len()).filter(|&i| names[i] != b"__dyld_private");
        let deferred = (0..names.len()).filter(|&i| names[i] == b"__dyld_private");
        for i in ordinary.chain(deferred) {
            let name = names[i];
            data.entries[i].0.stroff = if name.is_empty() { 1 } else { off };
            if !name.is_empty() { off += name.len() as u32 + 1; }
        }
        off as usize
    } else {
        layout_strings(&mut data.entries, &names)
    };
    data.names = names;""")
