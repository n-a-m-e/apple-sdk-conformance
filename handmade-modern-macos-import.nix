# Experimental legacy macOS dynamic-binding layout; keep qualified
# return-only, modern iOS and ARM64 closures unchanged.
{ version ? "22" }:
assert version == "22";
(import ./handmade-modern-macos-legacy.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/SyntheticSections.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/SyntheticSections.cpp; fi
    python3 - "$file" <<'PY'
    import sys
    from pathlib import Path
    p=Path(sys.argv[1])
    s=p.read_text()
    profile="target->cpuType == CPU_TYPE_X86_64 && config->platform() == PLATFORM_MACOS && config->platformInfo.target.MinDeployment < VersionTuple(10, 14) && !config->emitChainedFixups"
    old="align = target->cpuType == CPU_TYPE_X86_64 ? 2 : 4;"
    new="align = ("+profile+") ? 1 : (target->cpuType == CPU_TYPE_X86_64 ? 2 : 4);"
    assert s.count(old)==1
    s=s.replace(old,new,1)
    start=s.index("void BindingSection::finalizeContents()")
    end=s.index("void BindingSection::writeTo",start)
    part=s[start:end]
    old="""    os << flags << sym->getName() << '\0'
       << static_cast<uint8_t>(BIND_OPCODE_SET_TYPE_IMM | BIND_TYPE_POINTER);
    int16_t ordinal = ordinalForSymbol(*sym);
    if (ordinal != lastOrdinal) {
      encodeDylibOrdinal(ordinal, os);
      lastOrdinal = ordinal;
    }"""
    # Python literal uses a raw string for the C++ escaped NUL.
    old=old.replace(chr(0),r"\0")
    new="""    bool legacyOrder = """+profile+""";
    int16_t ordinal = ordinalForSymbol(*sym);
    if (legacyOrder && ordinal != lastOrdinal)
      encodeDylibOrdinal(ordinal, os);
    os << flags << sym->getName() << '\0'
       << static_cast<uint8_t>(BIND_OPCODE_SET_TYPE_IMM | BIND_TYPE_POINTER);
    if (ordinal != lastOrdinal) {
      if (!legacyOrder)
        encodeDylibOrdinal(ordinal, os);
      lastOrdinal = ordinal;
    }"""
    new=new.replace(chr(0),r"\0")
    assert part.count(old)==1, "binding order anchor"
    p.write_text(s[:start]+part.replace(old,new,1)+s[end:])
    PY
  '';
})
