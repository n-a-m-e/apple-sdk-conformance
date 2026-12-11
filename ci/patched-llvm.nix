# A linker executable derivation is identified by version and source patch
# set, not by target architecture or runtime headerpad option.
{ tool }:
let
  family = if tool.modernHeaderReservation or false then "reserve"
    else if tool.alignX86Stubs or false then "align2"
    else if tool.skipOpportunisticBinder or false then "binder"
    else "layout";
  version = tool.version;
  definitions = {
    reserve = ../handmade-modern-header-reservation.nix;
    align2 = ../handmade-modern-x86-stubs.nix;
    binder = ../handmade-modern-binder.nix;
    layout = ../minidarwin-native-linker.nix;
  };
in
assert tool.kind == "patched-lld";
assert !(tool.modernHeaderReservation or false) || ((tool.alignX86Stubs or false) && (tool.skipOpportunisticBinder or false));
{ key = "llvm" + version + "-" + family;
  package = import definitions.${family} { inherit version; };
}
