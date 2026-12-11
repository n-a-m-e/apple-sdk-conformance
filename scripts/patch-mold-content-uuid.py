"""Consolidated opt-in modern content UUID patch for pinned Rust Mold."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/passes.rs"
s=p.read_text()
limit=int(sys.argv[2]) if len(sys.argv)>2 else 16941640
assert limit in (1081520,16941640)
a=s.index("pub fn compute_uuid<E: Target>(")
b=s.index("/// ld64's -print_statistics",a)
part=s[a:b]
def replace(old,new):
    global part
    assert part.count(old)==1,old
    part=part.replace(old,new)
replace("    let set_uuid = |uuid: &[u8], buf: &mut [u8]| {", """    // Debug region boundaries from the actual generated symbol/string tables.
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
    let small_content_uuid = ctx.args.uuid && !ctx.args.random_uuid
        && matches!(ctx.args.output_type, MH_EXECUTE | MH_DYLIB | MH_BUNDLE)
        && debug_regions.is_some()
        && buf.len() <= LIMIT
        && (sig_start == buf.len() || (ctx.args.adhoc_codesign
            && buf[sig_start..].iter().all(|&b| b == 0)));
    let set_uuid = |uuid: &[u8], buf: &mut [u8]| {""".replace("LIMIT",str(limit)))
replace("uuid[6] = (uuid[6] & 0x0f) | 0x40; // version 4",
        "uuid[6] = (uuid[6] & 0x0f) | if small_content_uuid { 0x30 } else { 0x40 };")
replace("        flat.extend(hashes.concat());", """        if small_content_uuid {
            // Use the actual output leaf and the actual zero-UUID linker buffer.
            let leaf = ctx.args.output_install_name().rsplit(|&b| b == b'/').next().unwrap();
            flat.clear();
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
        } else {
            flat.extend(hashes.concat());
        }""")
p.write_text(s[:a]+part+s[b:])
