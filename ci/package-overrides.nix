# The same native patch resolution and typed build overrides for all derivations.
{ pkgs, definition, base }:
let
  patches = import ./patches.nix { inherit pkgs definition; };
  options = definition.buildOptions or {};
  keepPackaging = options.packagingPatches or true;
in
if patches == [] && options == {} then base else base.overrideAttrs (old:
  { patches = (if keepPackaging then old.patches or [] else []) ++ patches; }
  // (if options ? doCheck then { inherit (options) doCheck; } else {})
  // (if options ? cmakeFlags then { cmakeFlags = (old.cmakeFlags or []) ++ options.cmakeFlags; } else {}))
