"""Opt-in extension to the verified unsigned UUID path for ad hoc signed buffers and salt."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/passes.rs"
s=p.read_text()
old="""        && !ctx.args.adhoc_codesign && ctx.args.output_type == MH_EXECUTE
        && sig_start <= 1081520 && sig_start == buf.len();"""
new="""        && ctx.args.output_type == MH_EXECUTE
        && buf.len() <= 1081520
        && (sig_start == buf.len() || (ctx.args.adhoc_codesign
            && buf[sig_start..].iter().all(|&b| b == 0)));"""
assert s.count(old)==1
s=s.replace(old,new)
old="""            if sig_start < 32768 {
                crate::util::sha256(&buf[..sig_start], &mut inner);
            } else {
                let mut leaves = Vec::new();
                for chunk in buf[..sig_start].chunks(16384) {"""
new="""            if buf.len() < 32768 {
                crate::util::sha256(buf, &mut inner);
            } else {
                let mut leaves = Vec::new();
                for chunk in buf.chunks(16384) {"""
assert s.count(old)==1
s=s.replace(old,new)
old="""            flat.extend_from_slice(leaf.as_bytes());
            flat.extend_from_slice(&inner);"""
new="""            flat.extend_from_slice(leaf.as_bytes());
            flat.extend_from_slice(&ctx.args.uuid_salt);
            flat.extend_from_slice(&inner);"""
assert s.count(old)==1
p.write_text(s.replace(old,new))
