# Nix's native patch phase, no source copy in Git.
{ pkgs, definition }:
map (p: assert builtins.hashFile "sha256" (../. + "/${p.path}") == p.sha256;
  ../. + "/${p.path}") (definition.patches or [])
++ map (p: pkgs.fetchpatch2 { inherit (p) url hash; }) (definition.upstreamPatches or [])
