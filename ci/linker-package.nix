{ id, system ? builtins.currentSystem }:
let
  definition = (import ./registry.nix {}).linkers.${id};
  pkgs = (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system};
  base = if definition.kind == "mold" then (import ./mold-package.nix { inherit system; inherit (definition) profile; diagnostic = definition.identity == "synthetic"; }).package
    else if definition.kind == "cctools" then (import ./cctools-packages.nix).classic
    else if definition.kind == "lld" then import ./lld-package.nix { inherit pkgs; inherit (definition) version; }
    else throw "Native Apple toolchains are installed, never patched here";
in import ./package-overrides.nix { inherit pkgs definition base; }
