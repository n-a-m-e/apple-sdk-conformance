"""Extend the verified single-entry legacy helper correction to two entries.
The native two-entry section is 16 + 12*2 - 2 = 38 bytes.
Keep inter-entry alignment and all other profiles unchanged.
"""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/chunks/stub_helper.rs"
s=p.read_text()
old="&& ctx.stubs.lazy.len() == 1 {\n        ctx.stub_helper.hdr.size -= 2;"
new="&& matches!(ctx.stubs.lazy.len(), 1 | 2) {\n        ctx.stub_helper.hdr.size -= 2;"
assert s.count(old)==1
p.write_text(s.replace(old,new,1))
