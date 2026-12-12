{ id, system ? builtins.currentSystem, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system}, inputs ? {} }:
let
  definition = (import ./registry.nix {}).linkers.${id};
  base = if definition.kind == "mold" then (import ./mold-package.nix { inherit system pkgs; source = inputs.mold or (import ./fetch-source.nix (import ./sources.nix).mold); inherit (definition) profile; diagnostic = definition.identity == "synthetic"; }).package
    else if definition.kind == "cctools" then (import ./cctools-packages.nix { inherit pkgs inputs; }).classic
    else if definition.kind == "lld" then import ./lld-package.nix { inherit pkgs inputs; inherit (definition) version; }
    else throw "Native Apple toolchains are installed, never patched here";
in import ./package-overrides.nix { inherit pkgs definition base; }
