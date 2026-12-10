# Source-level layout hypothesis: x86-64 stubs are six-byte instructions,
# Apple modern uses 2-byte section alignment, and upstream LLD uses 4.
# Preserve all other architectures and the original input objects.
{ version ? "23" }:
(import ./handmade-modern-binder.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/SyntheticSections.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/SyntheticSections.cpp; fi
    python3 - "$file" <<'PY'
    import sys
    from pathlib import Path
    p=Path(sys.argv[1])
    s=p.read_text()
    start=s.index("StubsSection::StubsSection()")
    end=s.index("uint64_t StubsSection::getSize()",start)
    chunk=s[start:end]
    assert chunk.count("  align = 4;")==1
    assert "reserved2 = target->stubSize;" in chunk
    chunk=chunk.replace("  align = 4;", "  align = target->cpuType == CPU_TYPE_X86_64 ? 2 : 4;",1)
    p.write_text(s[:start]+chunk+s[end:])
    PY
  '';
})
