# Use the exact same pinned source and patch resolver as the package builds.
{ id, system ? builtins.currentSystem }:
let
  registry = import ./registry.nix {};
  definition = registry.linkers.${id};
  pkgs = (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system};
  src = (import ./fetch-source.nix (import ./sources.nix).mold).outPath;
in
assert definition.kind == "mold" && definition.identity == "genuine";
pkgs.applyPatches {
  name = "mold-macho-test-source-" + id;
  inherit src;
  patches = import ./patches.nix { inherit pkgs definition; };
}
