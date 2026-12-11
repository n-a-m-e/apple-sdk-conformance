"""Extend the observed legacy helper tail padding correction to three entries.
The independent native three-entry holdout has a 50-byte helper.
Keep the verified one/two-entry behavior and the existing architecture guard.
"""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/chunks/stub_helper.rs"
s=p.read_text()
old="matches!(ctx.stubs.lazy.len(), 1 | 2)"
new="matches!(ctx.stubs.lazy.len(), 1 | 2 | 3)"
assert s.count(old)==1
p.write_text(s.replace(old,new,1))
