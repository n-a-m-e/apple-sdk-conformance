# Nixpkgs supplies pinned LLD and shared libLLVM; all custom patches are data.
{ pkgs, version, inputs ? {} }:
let
  sources = import ./sources.nix;
  selectedPkgs = if version == "17" then (inputs.nixpkgs17 or (builtins.getFlake (sources.llvmNixpkgs version))).legacyPackages.${pkgs.system} else pkgs;
  base = selectedPkgs."llvmPackages_${version}".lld;
in assert base.version == (import ./sources.nix).llvmReleases.${version};
base
