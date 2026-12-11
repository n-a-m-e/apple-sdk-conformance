# Nixpkgs supplies pinned LLD and shared libLLVM; all custom patches are data.
{ pkgs, version }:
let
  base = pkgs."llvmPackages_${version}".lld;
in assert base.version == (import ./sources.nix).llvmReleases.${version};
base
