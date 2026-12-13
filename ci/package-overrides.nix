# Use Nix's ordered patch phase.
{ pkgs, definition, base }:
let
  patches = import ./patches.nix { inherit pkgs definition; };
  keepPackaging = definition.packagingPatches or true;
in
assert !(definition ? packageAttrs);
if patches == [] && keepPackaging then base else base.overrideAttrs (old: {
  patches = (if keepPackaging then old.patches or [] else []) ++ patches;
})
