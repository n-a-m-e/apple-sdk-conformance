# Reuse Nixpkgs LLD and its shared libLLVM. Exact release pins are centralized.
# Identical hunk bodies share a patch; standard patch handles line offsets.
{ pkgs, version }:
let
  releases = (import ./sources.nix).llvmReleases;
  base = pkgs."llvmPackages_${version}".lld;
  patches = {
    "18" = [ ../patches/llvm18-layout.patch ];
    "19" = [ ../patches/llvm19-20-layout.patch ];
    "20" = [ ../patches/llvm19-20-layout.patch ];
    "21" = [ ../patches/llvm21-23-layout.patch ];
    "22" = [ ../patches/llvm22-layout.patch ];
    "23" = [ ../patches/llvm21-23-layout.patch ];
  };
in
assert base.version == releases.${version};
base.overrideAttrs (old: {
  patches = (old.patches or []) ++ patches.${version};
})
