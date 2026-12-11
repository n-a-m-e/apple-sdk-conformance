"""Opt-in native Rust Mach-O small unsigned UUID algorithm experiment.
No reference bytes, output mutation after link, or tool identity changes.
"""
from pathlib import Path
import sys

p=Path(sys.argv[1])/"macho/passes.rs"
s=p.read_text()
a=s.index("pub fn compute_uuid<E: Target>(")
b=s.index("/// ld64's -print_statistics",a)
part=s[a:b]
old="    let set_uuid = |uuid: &[u8], buf: &mut [u8]| {"
new="""    // Restrict this experimental content domain to small unsigned executables.
    let small_content_uuid = ctx.args.uuid && !ctx.args.random_uuid
        && !ctx.args.adhoc_codesign && ctx.args.output_type == MH_EXECUTE
        && sig_start < 32768 && sig_start == buf.len();
    let set_uuid = |uuid: &[u8], buf: &mut [u8]| {"""
assert part.count(old)==1
part=part.replace(old,new)
old="uuid[6] = (uuid[6] & 0x0f) | 0x40; // version 4"
assert part.count(old)==1
part=part.replace(old,"uuid[6] = (uuid[6] & 0x0f) | if small_content_uuid { 0x30 } else { 0x40 };")
old="        flat.extend(hashes.concat());"
assert part.count(old)==1
part=part.replace(old,"""        if small_content_uuid {
            // Use the actual output leaf and the actual zero-UUID linker buffer.
            let leaf = Path::new(&ctx.args.output).file_name().expect("output leaf");
            let mut inner = [0; 32];
            crate::util::sha256(&buf[..sig_start], &mut inner);
            flat.clear();
            flat.push(b'/');
            flat.extend_from_slice(leaf.as_bytes());
            flat.extend_from_slice(&inner);
        } else {
            flat.extend(hashes.concat());
        }""")
p.write_text(s[:a]+part+s[b:])
