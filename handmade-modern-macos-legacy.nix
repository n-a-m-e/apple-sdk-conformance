# Isolated legacy macOS compatibility experiment. Keep previous derivations
# immutable, modern version metadata intact and no reference bytes in outputs.
{ version ? "22" }:
assert version == "22";
(import ./handmade-modern-small-uuid.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/SyntheticSections.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/SyntheticSections.cpp; fi
    writer="$(dirname "$file")/Writer.cpp"
    python3 - "$file" "$writer" <<'PY'
    import sys,re
    from pathlib import Path
    p,w=map(Path,sys.argv[1:])
    s=p.read_text()
    pattern=r"(if \(target->cpuType == CPU_TYPE_X86_64\)\s*\n\s*)pad \+= 32;"
    s,n=re.subn(pattern,lambda m:m.group(1)+"pad += (config->platform() == PLATFORM_MACOS && config->platformInfo.target.MinDeployment < VersionTuple(10, 14)) ? 16 : 32;",s)
    assert n==1, "legacy reservation anchor"
    # Apple modern ld omits the obsolete LIB64 capability in the tested
    # legacy macOS executable profile. Keep the upstream rule elsewhere.
    old="config->platformInfo.target.MinDeployment >= VersionTuple(10, 5))"
    new="config->platformInfo.target.MinDeployment >= VersionTuple(10, 14))"
    assert s.count(old)==1, "legacy macOS CPU subtype anchor"
    s=s.replace(old,new,1)
    p.write_text(s)
    s=w.read_text()
    old="config->platform() == PLATFORM_IOSSIMULATOR &&"
    new="""(config->platform() == PLATFORM_IOSSIMULATOR ||
           (config->platform() == PLATFORM_MACOS &&
            config->platformInfo.target.MinDeployment < VersionTuple(10, 14))) &&"""
    # Anchor to the new UUID path, not unrelated platform predicates.
    start=s.index("// Restrict to the verified small unsigned")
    end=s.index("std::vector<ArrayRef<uint8_t>> chunks = split",start)
    part=s[start:end]
    assert part.count(old)==1
    w.write_text(s[:start]+part.replace(old,new,1)+s[end:])
    PY
  '';
})
