{ id, definition, system ? builtins.currentSystem, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system}, inputs ? {} }:
let
  base = if definition.kind == "mold" then (import ./mold-package.nix { inherit system pkgs; source = inputs.mold or (builtins.fetchTree (import ./sources.nix).mold); inherit (definition) profile; }).package
    else if definition.kind == "cctools" then (import ./cctools-packages.nix { inherit pkgs inputs; }).classic
    else if definition.kind == "lld" then import ./lld-package.nix { inherit pkgs inputs; inherit (definition) version; }
    else throw "Native Apple toolchains are installed, never patched here";
in import ./package-overrides.nix { inherit pkgs definition base; }
