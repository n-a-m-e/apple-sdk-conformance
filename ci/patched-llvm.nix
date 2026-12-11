# A linker executable derivation is identified by version and source patch
# set, not by target architecture or runtime headerpad option.
{ tool }:
let
  family = if tool.legacyMacosTables or false then "macostables"
    else if tool.legacyMacosImports or false then "macosimports"
    else if tool.smallArm64Uuid or false then "arm64smalluuid"
    else if tool.legacyMacos or false then "legacymacos"
    else if tool.smallContentUuid or false then "smalluuid"
    else if tool.modernHeaderReservation or false then "reserve"
    else if tool.alignX86Stubs or false then "align2"
    else if tool.skipOpportunisticBinder or false then "binder"
    else "layout";
  version = tool.version;
  definitions = {
    macostables = ../handmade-modern-macos-tables.nix;
    macosimports = ../handmade-modern-macos-import.nix;
    arm64smalluuid = ../handmade-modern-arm64-small-uuid.nix;
    legacymacos = ../handmade-modern-macos-legacy.nix;
    smalluuid = ../handmade-modern-small-uuid.nix;
    reserve = ../handmade-modern-header-reservation.nix;
    align2 = ../handmade-modern-x86-stubs.nix;
    binder = ../handmade-modern-binder.nix;
    layout = ../minidarwin-native-linker.nix;
  };
  base = import definitions.${family} { inherit version; };
  diagnostic = tool.appleMetadataDiagnostic or false;
in
assert tool.kind == "patched-lld";
assert !(tool.legacyMacosTables or false) || (tool.legacyMacosImports or false);
assert !(tool.legacyMacosImports or false) || ((tool.legacyMacos or false) && !(tool.smallArm64Uuid or false));
assert !(tool.smallArm64Uuid or false) || (tool.legacyMacos or false);
assert !(tool.legacyMacos or false) || (tool.smallContentUuid or false);
assert !(tool.smallContentUuid or false) || (tool.modernHeaderReservation or false);
assert !(tool.modernHeaderReservation or false) || ((tool.alignX86Stubs or false) && (tool.skipOpportunisticBinder or false));
{ key = "llvm" + version + "-" + family + (if diagnostic then "-synthetic-identity" else "");
  package = if !diagnostic then base else base.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      file=MachO/Writer.cpp
      if [ ! -f "$file" ]; then file=lld/MachO/Writer.cpp; fi
      python3 ${../scripts/patch-lld-apple-metadata.py} "$file" ${../ci/apple-metadata-compatibility.json}
    '';
  });
}
