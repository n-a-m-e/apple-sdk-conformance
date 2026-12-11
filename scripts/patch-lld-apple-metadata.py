"""Opt-in LLD writer variant, for synthetic-identity diagnostics only."""
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
reference=json.loads(Path(sys.argv[2]).read_text())["reference"]
s=p.read_text()
def replace(old,new):
    global s
    assert s.count(old)==1,old
    s=s.replace(old,new,1)
replace("""    t->tool = TOOL_LLD;
    t->version = encodeVersion(VersionTuple(
        LLVM_VERSION_MAJOR, LLVM_VERSION_MINOR, LLVM_VERSION_PATCH));""",f"""    // Explicit experimental identity; never a claim of Apple provenance.
    t->tool = {reference['tool']};
    t->version = {reference['version']};""")
if '#include "llvm/Support/SHA256.h"' not in s:
    replace('#include "llvm/Support/Path.h"','#include "llvm/Support/Path.h"\n#include "llvm/Support/SHA256.h"')
if '#include <cstdlib>' not in s:
    replace('#include "llvm/Support/Path.h"','#include "llvm/Support/Path.h"\n#include <cstdlib>')
replace('  mutable uint8_t *uuidBuf;',"""  void writeDiagnosticContentUuid(ArrayRef<uint8_t> digest) const {
    assert(digest.size() >= 16);
    memcpy(uuidBuf, digest.data(), 16);
    uuidBuf[6] = (uuidBuf[6] & 0x0f) | 0x30;
    uuidBuf[8] = (uuidBuf[8] & 0x3f) | 0x80;
  }

  mutable uint8_t *uuidBuf;""")
replace('  std::vector<ArrayRef<uint8_t>> chunks = split(data, 1024 * 1024);',"""  // Scope to the qualified unsigned, non-debug Handmade C/return-only
  // diagnostic fixtures; normal UUID generation remains a separate control.
  if (std::getenv("CG_DIAGNOSTIC_CONTENT_UUID") &&
      config->outputType == MH_EXECUTE && !codeSignatureSection &&
      data.size() <= 16941640) {
    SHA256 outer;
    outer.update(StringRef("/"));
    outer.update(sys::path::filename(config->finalOutput));
    if (data.size() < 32768) {
      auto inner = SHA256::hash(data);
      outer.update(ArrayRef<uint8_t>(inner));
    } else {
      SHA256 region;
      for (size_t offset = 0; offset < data.size(); offset += 16384) {
        auto page = SHA256::hash(data.slice(offset, std::min<size_t>(16384, data.size() - offset)));
        region.update(ArrayRef<uint8_t>(page));
      }
      auto inner = region.final();
      outer.update(ArrayRef<uint8_t>(inner));
    }
    auto digest = outer.final();
    uuidCommand->writeDiagnosticContentUuid(ArrayRef<uint8_t>(digest));
    return;
  }
  std::vector<ArrayRef<uint8_t>> chunks = split(data, 1024 * 1024);""")
p.write_text(s)
