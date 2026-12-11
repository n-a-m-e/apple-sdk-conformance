# Opt-in empirical modern Apple executable reservation model.
# Scope to the tested iOS/macOS platforms, architectures and MH_EXECUTE.
# No change to other linker variants, dylibs, bundles or explicit SDK identity.
{ version ? "22" }:
assert version == "22";
(import ./handmade-modern-x86-stubs.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/SyntheticSections.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/SyntheticSections.cpp; fi
    python3 - "$file" <<'PY'
    import sys
    from pathlib import Path
    p=Path(sys.argv[1])
    s=p.read_text()
    old="  uint64_t size = target->headerSize + sizeOfCmds + config->headerPad;"
    new="""  uint64_t pad = config->headerPad;
      if (config->outputType == MH_EXECUTE &&
          (target->cpuType == CPU_TYPE_X86_64 ||
           config->arch() == AK_arm64) &&
          (config->platform() == PLATFORM_MACOS ||
           config->platform() == PLATFORM_IOSSIMULATOR ||
           config->platform() == PLATFORM_IOS)) {
        pad = pad < 32 ? 32 : pad;
        if (target->cpuType == CPU_TYPE_X86_64)
          pad += 32;
        if (config->platform() == PLATFORM_IOSSIMULATOR)
          pad += 16;
      }
      uint64_t size = target->headerSize + sizeOfCmds + pad;"""
    assert s.count(old)==1
    p.write_text(s.replace(old,new,1))
    PY
  '';
})
