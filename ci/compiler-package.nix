{ id, system ? builtins.currentSystem }:
let
  definition = (import ./registry.nix {}).compilers.${id};
  pkgs = (builtins.getFlake definition.nixpkgs).legacyPackages.${system};
  base = pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package) pkgs;
  patches = import ./patches.nix { inherit pkgs definition; };
in assert definition.kind == "nix";
if patches == [] then base else base.overrideAttrs (old: { patches = (old.patches or []) ++ patches; })
