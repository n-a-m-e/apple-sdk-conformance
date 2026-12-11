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
    # Extract the existing symbol/type emission verbatim, without relying
    # on Nix heredoc indentation or escaped character literals.
    a=part.index("os << flags << sym->getName()")
    b=part.index("int16_t ordinal = ordinalForSymbol(*sym);",a)
    c=part.index("std::vector<BindIR> opcodes;",b)
    symbol=part[a:b]
    ordinal=part[b:c]
    assert ordinal.count("encodeDylibOrdinal(ordinal, os);")==1
    assert ordinal.count("lastOrdinal = ordinal;")==1
    new="bool legacyOrder = "+profile+";\n    int16_t ordinal = ordinalForSymbol(*sym);\n    if (legacyOrder && ordinal != lastOrdinal)\n      encodeDylibOrdinal(ordinal, os);\n    "+symbol+ordinal.split(";",1)[1].lstrip().replace("encodeDylibOrdinal(ordinal, os);","if (!legacyOrder) encodeDylibOrdinal(ordinal, os);",1)
    part=part[:a]+new+part[c:]
    p.write_text(s[:start]+part+s[end:])
    PY
  '';
})
