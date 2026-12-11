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
    import sys
    from pathlib import Path
    p,w=map(Path,sys.argv[1:])
    s=p.read_text()
    old="""        if (target->cpuType == CPU_TYPE_X86_64)
          pad += 32;"""
    new="""        if (target->cpuType == CPU_TYPE_X86_64)
          pad += (config->platform() == PLATFORM_MACOS &&
                  config->platformInfo.target.MinDeployment < VersionTuple(10, 14)) ? 16 : 32;"""
    assert s.count(old)==1
    p.write_text(s.replace(old,new,1))
    s=w.read_text()
    old="config->platform() == PLATFORM_IOSSIMULATOR &&"
    new="""(config->platform() == PLATFORM_IOSSIMULATOR ||
           (config->platform() == PLATFORM_MACOS &&
            config->platformInfo.target.MinDeployment < VersionTuple(10, 14))) &&"""
    # Anchor to the new UUID path, not unrelated platform predicates.
    start=s.index("  // Restrict to the verified small unsigned")
    end=s.index("std::vector<ArrayRef<uint8_t>> chunks = split",start)
    part=s[start:end]
    assert part.count(old)==1
    w.write_text(s[:start]+part.replace(old,new,1)+s[end:])
    PY
  '';
})
