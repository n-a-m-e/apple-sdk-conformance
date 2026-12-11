{ id, system ? builtins.currentSystem, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system} }:
let
  definition = (import ./registry.nix {}).compilers.${id};
  base = pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package) pkgs;
in assert definition.kind == "nix";
import ./package-overrides.nix { inherit pkgs definition base; }
