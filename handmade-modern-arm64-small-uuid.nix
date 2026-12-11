# Independent small ARM64 legacy unsigned fixture experiment.
# No changes to standard device encryption, metadata, or large-file UUIDs.
{ version ? "22" }:
assert version == "22";
(import ./handmade-modern-macos-legacy.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/Writer.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/Writer.cpp; fi
    python3 - "$file" <<'PY'
    import sys,re
    from pathlib import Path
    p=Path(sys.argv[1])
    s=p.read_text()
    start=s.index("// Restrict to the verified small unsigned")
    end=s.index("std::vector<ArrayRef<uint8_t>> chunks = split",start)
    part=s[start:end]
    pattern=r"target->cpuType == CPU_TYPE_X86_64 &&\s*\(config->platform\(\) == PLATFORM_IOSSIMULATOR \|\|\s*\(config->platform\(\) == PLATFORM_MACOS &&\s*config->platformInfo.target.MinDeployment < VersionTuple\(10, 14\)\)\) &&"
    replacement="""((target->cpuType == CPU_TYPE_X86_64 &&
          (config->platform() == PLATFORM_IOSSIMULATOR ||
           (config->platform() == PLATFORM_MACOS &&
            config->platformInfo.target.MinDeployment < VersionTuple(10, 14)))) ||
         (config->arch() == AK_arm64 && config->platform() == PLATFORM_IOS &&
          config->platformInfo.target.MinDeployment < VersionTuple(12, 0) &&
          !config->emitEncryptionInfo)) &&"""
    part,n=re.subn(pattern,replacement,part)
    assert n==1, "small unsigned ARM64 UUID predicate"
    p.write_text(s[:start]+part+s[end:])
    PY
  '';
})
