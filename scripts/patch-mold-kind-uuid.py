"""Extend recovered non-debug UUID generation to tested Mach-O output kinds."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/passes.rs"
s=p.read_text()
old="        && ctx.args.output_type == MH_EXECUTE\n        && buf.len() <= 1081520"
new="        && matches!(ctx.args.output_type, MH_EXECUTE | MH_DYLIB | MH_BUNDLE)\n        && ctx.symtab.nstabs == 0\n        && buf.len() <= 1081520"
assert s.count(old)==1
s=s.replace(old,new)
old='            let leaf = Path::new(&ctx.args.output).file_name().expect("output leaf");'
new="""            let leaf = ctx.args.output_install_name().rsplit(|&b| b == b'/').next().unwrap();"""
assert s.count(old)==1
s=s.replace(old,new)
old="            flat.extend_from_slice(leaf.as_bytes());"
assert s.count(old)==1
p.write_text(s.replace(old,"            flat.extend_from_slice(leaf);"))
