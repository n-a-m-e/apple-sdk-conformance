# Standard source patch; same empirical reservation model as the former Python edit.
# Nixpkgs LLD's sourceRoot is lld; the unified diff is relative to that root.
{ version ? "22" }:
assert version == "22";
(import ./handmade-modern-x86-stubs.nix { inherit version; }).overrideAttrs (old: {
  patches = (old.patches or []) ++ [ ./patches/llvm22-header-reservation.patch ];
})
