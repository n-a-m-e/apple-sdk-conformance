"""Opt-in modern single-record compact unwind layout, based on native observations."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"macho/chunks/unwind_info.rs"
s=p.read_text()
def replace(old,new):
    global s
    assert s.count(old)==1,old
    s=s.replace(old,new)
replace("    let lsda_off = page1_off + (pages.len() + 1) * 12;",
"""    // Narrow experimental domain: one compressed record, no personalities or LSDA.
    // Native modern tables reserve a third index-sized slot and a trailing word.
    let modern_single = !ctx.args.lazy_binding && pages.len() == 1
        && records.len() == 1 && personalities.is_empty() && num_lsda == 0;
    let index_padding = if modern_single { 12 } else { 0 };
    let lsda_off = page1_off + (pages.len() + 1) * 12 + index_padding;""")
replace("    push32(&mut page1, (end + 1).wrapping_sub(base) as u32);",
"""    let sentinel = if modern_single { end } else { end + 1 };
    push32(&mut page1, sentinel.wrapping_sub(base) as u32);""")
replace("    buf.extend_from_slice(&page1);\n    buf.extend_from_slice(&lsda);",
"""    buf.extend_from_slice(&page1);
    buf.resize(buf.len() + index_padding, 0);
    buf.extend_from_slice(&lsda);""")
replace("    buf.extend_from_slice(&page2);\n    buf",
"""    buf.extend_from_slice(&page2);
    if modern_single { buf.resize(buf.len() + 4, 0); }
    buf""")
p.write_text(s)
