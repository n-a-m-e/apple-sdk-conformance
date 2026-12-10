# Independent source-level experiment; retain the complete original SDK.
# LLD's referenceStubBinder is opportunistic and not required for correctness.
# The actual lazy-binding helper still requests its binder when necessary.
{ version ? "18" }:
(import ./minidarwin-native-linker.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/Driver.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/Driver.cpp; fi
    python3 - "$file" <<'PY'
    import sys
    from pathlib import Path
    p=Path(sys.argv[1])
    s=p.read_text()
    old="static void referenceStubBinder() {"
    assert s.count(old)==1, "upstream function changed"
    assert "config->emitChainedFixups = shouldEmitChainedFixups(args);" in s
    assert s.index("config->emitChainedFixups = shouldEmitChainedFixups(args);") < s.index("referenceStubBinder();")
    p.write_text(s.replace(old,old+"\n  if (config->emitChainedFixups)\n    return;",1))
    PY
  '';
})
