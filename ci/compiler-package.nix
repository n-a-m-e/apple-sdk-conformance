{ id, system ? builtins.currentSystem, inputs ? {}, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system} }:
let
  definition = (import ./registry.nix {}).compilers.${id};
  selectedPkgs = if definition.nixpkgs == (import ./sources.nix).nixpkgs then pkgs else (inputs.nixpkgs17 or (builtins.getFlake definition.nixpkgs)).legacyPackages.${system};
  base = selectedPkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package) selectedPkgs;
in assert definition.kind == "nix";
import ./package-overrides.nix { inherit definition base; pkgs = selectedPkgs; }
