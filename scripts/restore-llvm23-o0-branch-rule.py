"""Restore only AArch64's O0 branch inversion rule in the pinned LLVM23 source.
Run on an experimental source copy, not on a compiler or binary artifact.
"""
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
start=s.index("def AArch64O0PreLegalizerCombiner: GICombiner<")
end=s.index("let CombineAllMethodName",start)
part=s[start:end]
assert part.count("[optnone_combines,")==1
assert "opt_brcond_by_inverting_cond" not in part
part=part.replace("[optnone_combines,","[optnone_combines,\n                                        opt_brcond_by_inverting_cond,",1)
p.write_text(s[:start]+part+s[end:])
