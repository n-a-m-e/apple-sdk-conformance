# One Nixpkgs linker package selection and ordered patch list.
{ pkgs, version }:
let
  base = pkgs."llvmPackages_${version}".lld;
  releases = { "18" = "18.1.8"; "19" = "19.1.7"; "20" = "20.1.8"; "21" = "21.1.8"; "22" = "22.1.8"; "23" = "23.1.5"; };
  patches = {
    "20" = [ ../patches/llvm20-layout.patch ];
    "23" = [ ../patches/llvm23-layout.patch ];
    "18" = [ ../patches/llvm18-layout.patch ];
    "19" = [ ../patches/llvm19-layout.patch ];
    "21" = [ ../patches/llvm21-layout.patch ];
    "22" = [ ../patches/llvm22-layout.patch ];
  };
in
assert base.version == releases.${version};
if builtins.hasAttr version patches then
  base.overrideAttrs (old: { patches = (old.patches or []) ++ patches.${version}; })
else if version == "22" then import ../handmade-modern-header-reservation.nix { inherit version; }
else import ../handmade-modern-binder.nix { inherit version; }
