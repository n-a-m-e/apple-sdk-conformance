# Native derivation attributes and Nix's ordered patch phase.
{ pkgs, definition, base }:
let
  patches = import ./patches.nix { inherit pkgs definition; };
  attrs = definition.packageAttrs or {};
  keepPackaging = definition.packagingPatches or true;
in
if patches == [] && attrs == {} && keepPackaging then base else base.overrideAttrs (old:
  attrs // { patches = (if keepPackaging then old.patches or [] else []) ++ patches; })
