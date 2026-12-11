"""Opt-in extension of the small UUID patch, limited to validated unsigned domains."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/passes.rs"
s=p.read_text()
old="        && sig_start < 32768 && sig_start == buf.len();"
new="        && sig_start <= 1081520 && sig_start == buf.len();"
assert s.count(old)==1
s=s.replace(old,new)
old="            crate::util::sha256(&buf[..sig_start], &mut inner);"
new="""            if sig_start < 32768 {
                crate::util::sha256(&buf[..sig_start], &mut inner);
            } else {
                let mut leaves = Vec::new();
                for chunk in buf[..sig_start].chunks(16384) {
                    let mut digest = [0; 32];
                    crate::util::sha256(chunk, &mut digest);
                    leaves.extend_from_slice(&digest);
                }
                crate::util::sha256(&leaves, &mut inner);
            }"""
assert s.count(old)==1
p.write_text(s.replace(old,new))
