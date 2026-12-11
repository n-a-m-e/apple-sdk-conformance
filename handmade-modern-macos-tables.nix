# Legacy macOS serialization hypothesis. Preserve previous closures.
{ version ? "22" }:
assert version == "22";
(import ./handmade-modern-macos-import.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/SyntheticSections.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/SyntheticSections.cpp; fi
    python3 - "$file" <<'PY'
    import sys
    from pathlib import Path
    p=Path(sys.argv[1])
    s=p.read_text()
    profile="target->cpuType == CPU_TYPE_X86_64 && config->platform() == PLATFORM_MACOS && config->platformInfo.target.MinDeployment < VersionTuple(10, 14) && !config->emitChainedFixups && config->outputType == MH_EXECUTE"
    def edit(start,end,fn):
        global s
        a=s.index(start); b=s.index(end,a)
        s=s[:a]+fn(s[a:b])+s[b:]
    def symtab(part):
        anchor="auto addSymbol ="
        assert part.count(anchor)==1
        part=part.replace(anchor,"bool legacyTables = "+profile+";\n  "+anchor,1)
        anchor="uint32_t strx = sortedStrings ? 0 : stringTableSection.addString(sym->getName());"
        assert part.count(anchor)==1
        part=part.replace(anchor,"uint32_t strx = (sortedStrings || (legacyTables && in.stubHelper && sym == in.stubHelper->dyldPrivate)) ? 0 : stringTableSection.addString(sym->getName());",1)
        anchor="entry.strx = stringTableSection.addString(entry.sym->getName());"
        assert part.count(anchor)==1
        part=part.replace(anchor,"if (!(legacyTables && in.stubHelper && entry.sym == in.stubHelper->dyldPrivate)) "+anchor,1)
        anchor="  emitStabs();"
        assert part.count(anchor)==1
        part=part.replace(anchor,"  if (legacyTables && in.stubHelper && in.stubHelper->dyldPrivate)\n    for (auto &entry : localSymbols)\n      if (entry.sym == in.stubHelper->dyldPrivate)\n        entry.strx = stringTableSection.addString(entry.sym->getName());\n"+anchor,1)
        return part
    edit("void SymtabSection::finalizeContents()", "uint32_t SymtabSection::getNumSymbols()",symtab)
    def finalize(part):
        anchor="  uint32_t off = 0;"
        assert part.count(anchor)==1
        return part.replace(anchor,"  if ("+profile+") {\n    uint32_t off = 0;\n    in.stubs->reserved1 = off;\n    off += in.stubs->getEntries().size();\n    in.got->reserved1 = off;\n    off += in.got->getEntries().size();\n    in.tlvPointers->reserved1 = off;\n    off += in.tlvPointers->getEntries().size();\n    if (in.lazyPointers) in.lazyPointers->reserved1 = off;\n    return;\n  }\n"+anchor,1)
    edit("void IndirectSymtabSection::finalizeContents()", "static uint32_t indirectValue",finalize)
    def write(part):
        anchor="  uint32_t off = 0;"
        assert part.count(anchor)==1
        return part.replace(anchor,"  if ("+profile+") {\n    uint32_t off = 0;\n    auto emit = [&](const auto &entries) {\n      for (const Symbol *sym : entries) write32le(buf + off++ * sizeof(uint32_t), indirectValue(sym));\n    };\n    emit(in.stubs->getEntries());\n    emit(in.got->getEntries());\n    emit(in.tlvPointers->getEntries());\n    if (in.lazyPointers) emit(in.stubs->getEntries());\n    return;\n  }\n"+anchor,1)
    edit("void IndirectSymtabSection::writeTo", "StringTableSection::StringTableSection",write)
    p.write_text(s)
    PY
  '';
})
