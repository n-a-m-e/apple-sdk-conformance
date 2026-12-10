"""Source-level experimental LLD 21 compatibility changes.

The output is generated normally by the linker. The original application,
SDK exports, LLVM object and reference payload are not edited. Each switch
is independent and defaults off. Not a claim of native Apple provenance.
"""
from pathlib import Path

def edit(path, changes):
    p=Path(path)
    s=p.read_text()
    for old,new in changes:
        assert s.count(old)==1,(path,old[:80],s.count(old))
        s=s.replace(old,new,1)
    p.write_text(s)

edit("MachO/UnwindInfoSection.cpp",[
    ('#include "UnwindInfoSection.h"', '#include "UnwindInfoSection.h"\n#include <cstdlib>'),
    ("""  unwindInfoSize =
      level2PagesOffset + secondLevelPages.size() * SECOND_LEVEL_PAGE_BYTES;""",
     """  unwindInfoSize =
      level2PagesOffset + secondLevelPages.size() * SECOND_LEVEL_PAGE_BYTES;
  // Earlier full pages remain 4 KiB. Only compact the final page, which
  // can be shorter in ld64's public compact-unwind implementation.
  if (const char *value = std::getenv("CG_COMPACT_LAST_UNWIND")) {
    if (!secondLevelPages.empty()) {
      const SecondLevelPage &last = secondLevelPages.back();
      size_t used = last.kind == UNWIND_SECOND_LEVEL_COMPRESSED
          ? sizeof(unwind_info_compressed_second_level_page_header) +
                sizeof(uint32_t) * (last.entryCount + last.localEncodings.size())
          : sizeof(unwind_info_regular_second_level_page_header) +
                sizeof(uint32_t) * 2 * last.entryCount;
      size_t alignment = std::strtoul(value, nullptr, 10);
      if (alignment == 4 || alignment == 8 || alignment == 16 || alignment == 32) {
        used = (used + alignment - 1) & ~(alignment - 1);
        if (used <= SECOND_LEVEL_PAGE_BYTES)
          unwindInfoSize -= SECOND_LEVEL_PAGE_BYTES - used;
      }
    }
  }"""),
    ("    pp += SECOND_LEVEL_PAGE_WORDS;","    if (&page != &secondLevelPages.back())\n      pp += SECOND_LEVEL_PAGE_WORDS;")
])
edit("MachO/Writer.cpp",[
    ('#include "Writer.h"', '#include "Writer.h"\n#include <cstdlib>'),
    ("  linkEditSegment->vmSize = addr - linkEditSegment->addr;",
     """  linkEditSegment->vmSize = addr - linkEditSegment->addr;
  if (std::getenv("CG_PAGE_LINKEDIT"))
    linkEditSegment->vmSize = alignToPowerOf2(linkEditSegment->vmSize,
                                            target->getPageSize());"""),
    ("  if (config->emitEncryptionInfo)\n    in.header->addLoadCommand(make<LCEncryptionInfo<LP>>());",
     """  if (config->emitEncryptionInfo && !std::getenv("CG_MODERN_COMMAND_ORDER"))
    in.header->addLoadCommand(make<LCEncryptionInfo<LP>>());"""),
    ("""  // This is down here to match ld64's load command order.
  if (config->outputType == MH_EXECUTE)
    in.header->addLoadCommand(make<LCMain>());""",
     """  // Experimental command ordering. Source version zero is the ordinary
  // unset source version, not a copied reference field.
  class LCZeroSourceVersion final : public LoadCommand {
    uint32_t getSize() const override { return sizeof(source_version_command); }
    void writeTo(uint8_t *buf) const override {
      auto *c = reinterpret_cast<source_version_command *>(buf);
      c->cmd = LC_SOURCE_VERSION;
      c->cmdsize = getSize();
      c->version = 0;
    }
  };
  if (config->outputType == MH_EXECUTE && std::getenv("CG_SOURCE_VERSION"))
    in.header->addLoadCommand(make<LCZeroSourceVersion>());
  if (config->outputType == MH_EXECUTE)
    in.header->addLoadCommand(make<LCMain>());
  if (config->emitEncryptionInfo && std::getenv("CG_MODERN_COMMAND_ORDER"))
    in.header->addLoadCommand(make<LCEncryptionInfo<LP>>());""")
])
edit("MachO/SyntheticSections.cpp",[
    ('#include "SyntheticSections.h"', '#include "SyntheticSections.h"\n#include <cstdlib>'),
    ("""void IndirectSymtabSection::finalizeContents() {
  uint32_t off = 0;""",
     """void IndirectSymtabSection::finalizeContents() {
  if (config->emitChainedFixups && std::getenv("CG_STUBS_FIRST")) {
    in.stubs->reserved1 = 0;
    in.got->reserved1 = in.stubs->getEntries().size();
    in.tlvPointers->reserved1 = in.got->reserved1 + in.got->getEntries().size();
    return;
  }
  uint32_t off = 0;"""),
    ("""void IndirectSymtabSection::writeTo(uint8_t *buf) const {
  uint32_t off = 0;""",
     """void IndirectSymtabSection::writeTo(uint8_t *buf) const {
  uint32_t off = 0;
  if (config->emitChainedFixups && std::getenv("CG_STUBS_FIRST")) {
    for (const Symbol *sym : in.stubs->getEntries())
      write32le(buf + off++ * sizeof(uint32_t), indirectValue(sym));
    for (const Symbol *sym : in.got->getEntries())
      write32le(buf + off++ * sizeof(uint32_t), indirectValue(sym));
    for (const Symbol *sym : in.tlvPointers->getEntries())
      write32le(buf + off++ * sizeof(uint32_t), indirectValue(sym));
    return;
  }""")
])


# Modern compact-unwind experiments are scoped to a single second-level page
# with no LSDA or personality records. Larger layouts retain the original path.
edit("MachO/UnwindInfoSection.cpp",[
    ("""  // Truncate the vector to 127 elements.""",
     """  if (std::getenv("CG_LOCAL_SINGLETON_ENCODINGS"))
    commonEncodings.erase(
        std::remove_if(commonEncodings.begin(), commonEncodings.end(),
                       [](const auto &e) { return e.second == 1; }),
        commonEncodings.end());

  // Truncate the vector to 127 elements."""),
    ("""  unwindInfoSize =
      level2PagesOffset + secondLevelPages.size() * SECOND_LEVEL_PAGE_BYTES;""",
     """  if (std::getenv("CG_ALIGN_UNWIND_PAGE") &&
      secondLevelPages.size() == 1 && personalities.empty() &&
      entriesWithLsda.empty())
    level2PagesOffset = (level2PagesOffset + 15) & ~uint64_t(15);
  unwindInfoSize =
      level2PagesOffset + secondLevelPages.size() * SECOND_LEVEL_PAGE_BYTES;"""),
    ("""        used = (used + alignment - 1) & ~(alignment - 1);""",
     """        if (std::getenv("CG_ALIGN_UNWIND_PAGE") &&
            secondLevelPages.size() == 1 && personalities.empty() &&
            entriesWithLsda.empty())
          used = ((level2PagesOffset + used + alignment - 1) &
                  ~(alignment - 1)) - level2PagesOffset;
        else
          used = (used + alignment - 1) & ~(alignment - 1);"""),
    ("""  uint64_t l2PagesOffset = level2PagesOffset;""",
     """  if (std::getenv("CG_ALIGN_UNWIND_PAGE") &&
      secondLevelPages.size() == 1 && personalities.empty() &&
      entriesWithLsda.empty())
    lsdaOffset = level2PagesOffset;
  uint64_t l2PagesOffset = level2PagesOffset;"""),
    ("""  auto *pp = reinterpret_cast<uint32_t *>(lep);""",
     """  auto *pp = reinterpret_cast<uint32_t *>(buf + level2PagesOffset);""")
])

# For non-debug executables, sort the external/undefined symbol groups and
# assign string offsets in final symbol-table order. Retain local/STABS path
# as a separate future experiment. No symbol names or values are synthesized.
edit("MachO/SyntheticSections.cpp",[
    ("""  auto addSymbol = [&](std::vector<SymtabEntry> &symbols, Symbol *sym) {
    uint32_t strx = stringTableSection.addString(sym->getName());
    symbols.push_back({sym, strx});
  };""",
     """  bool sortedStrings = std::getenv("CG_SORT_SYMBOL_STRINGS");
  auto addSymbol = [&](std::vector<SymtabEntry> &symbols, Symbol *sym) {
    uint32_t strx = sortedStrings ? 0 : stringTableSection.addString(sym->getName());
    symbols.push_back({sym, strx});
  };"""),
    ("""  emitStabs();
  uint32_t symtabIndex = stabs.size();""",
     """  if (sortedStrings) {
    auto byName = [](const SymtabEntry &a, const SymtabEntry &b) {
      return a.sym->getName() < b.sym->getName();
    };
    llvm::stable_sort(externalSymbols, byName);
    llvm::stable_sort(undefinedSymbols, byName);
    for (auto *group : {&localSymbols, &externalSymbols, &undefinedSymbols})
      for (auto &entry : *group)
        entry.strx = stringTableSection.addString(entry.sym->getName());
  }
  emitStabs();
  uint32_t symtabIndex = stabs.size();""")
])

# A chained-import string pool may reserve offset zero for the empty string.
# Shift all real name offsets and include the leading NUL in the size
# calculation; never change import ordinals, symbols or executable bytes
# after linking. Keep the control independently switchable.
edit("MachO/SyntheticSections.cpp",[
    ("  uint64_t nameOffset = 0;",
     """  uint64_t nameOffset = std::getenv("CG_CHAINED_EMPTY_STRING") ? 1 : 0;"""),
    ("  header->symbols_offset = curOffset();",
     """  header->symbols_offset = curOffset();
  if (std::getenv("CG_CHAINED_EMPTY_STRING"))
    *buf++ = 0;"""),
    ("""void ChainedFixupsSection::finalizeContents() {
  assert(target->wordSize == 8 && "Only 64-bit platforms are supported");
  assert(config->emitChainedFixups);""",
     """void ChainedFixupsSection::finalizeContents() {
  assert(target->wordSize == 8 && "Only 64-bit platforms are supported");
  assert(config->emitChainedFixups);
  if (std::getenv("CG_CHAINED_EMPTY_STRING"))
    ++symtabSize;""")
])

# Apple publishes the root-reservation/postorder layout algorithm in dyld
# mach_o_writer/ExportsTrieWriter.cpp (GenericTrieWriter::buildNodes).
# Reuse LLD's existing nodes, edge labels and terminal serialization.
# https://github.com/apple-oss-distributions/dyld/blob/main/mach_o_writer/ExportsTrieWriter.cpp
edit("MachO/ExportTrie.cpp",[
    ('#include "ExportTrie.h"', '#include "ExportTrie.h"\n#include <cstdlib>\n#include <limits>'),
    ("  sortAndBuild(exported, root, 0, 0);",
     """  sortAndBuild(exported, root, 0, 0);
  if (std::getenv("CG_POSTORDER_TRIE")) {
    for (TrieNode *node : nodes)
      llvm::sort(node->edges, [](const Edge &a, const Edge &b) {
        return a.substring < b.substring;
      });
    size_t offset = 0;
    for (const Edge &edge : root->edges)
      edge.child->offset = std::numeric_limits<uint32_t>::max();
    root->updateOffset(offset);
    auto visit = [&](auto &&self, TrieNode *node) -> void {
      for (const Edge &edge : node->edges)
        self(self, edge.child);
      node->updateOffset(offset);
    };
    for (const Edge &edge : root->edges)
      visit(visit, edge.child);
    return offset;
  }""")
])

# DYLD_CHAINED_PTR_64 and DYLD_CHAINED_PTR_64_OFFSET share the bind
# representation but not the rebase representation. Only test the latter
# when the linker has recorded no rebases anywhere in the image.
edit("MachO/SyntheticSections.h",[
    ("""  void addRebase(const InputSection *isec, uint64_t offset) {
    locations.emplace_back(isec, offset);
  }""",
     """  bool hasRebaseLocations = false;
  void addRebase(const InputSection *isec, uint64_t offset) {
    hasRebaseLocations = true;
    locations.emplace_back(isec, offset);
  }""")
])
edit("MachO/SyntheticSections.cpp",[
    ("  segInfo->pointer_format = DYLD_CHAINED_PTR_64;",
     """  segInfo->pointer_format =
      std::getenv("CG_BIND_ONLY_OFFSET_POINTERS") &&
              !in.chainedFixups->hasRebaseLocations
          ? DYLD_CHAINED_PTR_64_OFFSET
          : DYLD_CHAINED_PTR_64;""")
])

# Test the observed modern load-command timestamp convention independently.
# This field is not the actual wall-clock build time.
edit("MachO/Writer.cpp",[
    ("    c->dylib.timestamp = 0;",
     """    c->dylib.timestamp =
        std::getenv("CG_MODERN_DYLIB_TIMESTAMP") && type == LC_LOAD_DYLIB
            ? 2 : 0;""")
])
