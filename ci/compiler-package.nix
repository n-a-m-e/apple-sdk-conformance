{ id, system ? builtins.currentSystem }:
let
  definition = (import ./registry.nix {}).compilers.${id};
  pkgs = (builtins.getFlake definition.nixpkgs).legacyPackages.${system};
  base = pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package) pkgs;
in assert definition.kind == "nix";
import ./package-overrides.nix { inherit pkgs definition base; }
