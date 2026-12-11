"""Opt-in native debug UUID regions, derived from the linker's own layout."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/passes.rs"
s=p.read_text()
old="""    // Restrict this experimental content domain to small unsigned executables.
    let small_content_uuid"""
new="""    // Debug region boundaries from the actual generated symbol/string tables.
    // The modern native reference uses STABS indices/counts in byte units.
    let debug_regions = (|| -> Option<Vec<(usize, usize)>> {
        if ctx.symtab.nstabs == 0 {
            return Some(vec![(0, buf.len())]);
        }
        let mut excluded = Vec::new();
        let read32 = |pos: usize| -> Option<usize> {
            Some(u32::from_le_bytes(buf.get(pos..pos + 4)?.try_into().ok()?) as usize)
        };
        let mut pos = 32;
        for _ in 0..read32(16)? {
            let cmd = read32(pos)?;
            let size = read32(pos + 4)?;
            let end = pos.checked_add(size)?;
            if size < 8 || end > buf.len() { return None; }
            if cmd == 2 || (cmd == 0x19 && size >= 72
                && buf.get(pos + 8..pos + 24)? == b"__LINKEDIT\\0\\0\\0\\0\\0\\0") {
                excluded.push((pos, end));
            }
            pos = end;
        }
        if excluded.len() != 2 { return None; }
        let sym = ctx.symtab.hdr.fileoff as usize + ctx.symtab.stabs_start;
        let strings = ctx.strtab.hdr.fileoff as usize;
        let string_start = *ctx.symtab.stab_strx.first()? as usize;
        excluded.push((sym, sym + ctx.symtab.nstabs));
        excluded.push((strings + string_start, strings + ctx.symtab.strtab_size));
        excluded.sort_unstable();
        let mut ranges = Vec::new();
        let mut last = 0;
        for (a, z) in excluded {
            if last > a || a > z || z > buf.len() { return None; }
            if last < a { ranges.push((last, a)); }
            last = z;
        }
        if last < buf.len() { ranges.push((last, buf.len())); }
        Some(ranges)
    })();
    let small_content_uuid"""
assert s.count(old)==1
s=s.replace(old,new)
old="        && ctx.symtab.nstabs == 0"
assert s.count(old)==1
s=s.replace(old,"        && debug_regions.is_some()")
a=s.index("            let mut inner = [0; 32];",s.index("pub fn compute_uuid<E: Target>("))
z=s.index("        } else {\n            flat.extend(hashes.concat());",a)
s=s[:a]+"""            flat.clear();
            flat.push(b'/');
            flat.extend_from_slice(leaf);
            flat.extend_from_slice(&ctx.args.uuid_salt);
            for &(a, z) in debug_regions.as_ref().unwrap() {
                let region = &buf[a..z];
                let mut inner = [0; 32];
                if region.len() < 32768 {
                    crate::util::sha256(region, &mut inner);
                } else {
                    let mut leaves = Vec::new();
                    for chunk in region.chunks(16384) {
                        let mut digest = [0; 32];
                        crate::util::sha256(chunk, &mut digest);
                        leaves.extend_from_slice(&digest);
                    }
                    crate::util::sha256(&leaves, &mut inner);
                }
                flat.extend_from_slice(&inner);
            }
"""+s[z:]
p.write_text(s)
