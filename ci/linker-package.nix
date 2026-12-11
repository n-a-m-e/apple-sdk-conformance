{ id, system ? builtins.currentSystem }:
let
  definition = (import ./registry.nix {}).linkers.${id};
  pkgs = (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system};
  base = if definition.kind == "mold" then (import ./mold-package.nix { inherit system; inherit (definition) profile; }).package
    else if definition.kind == "cctools" then (import ./cctools-packages.nix).classic
    else if definition.kind == "lld" && definition.version == "22" then import ../handmade-modern-header-reservation.nix { inherit (definition) version; }
    else if definition.kind == "lld" then import ../handmade-modern-binder.nix { inherit (definition) version; }
    else throw "Native Apple toolchains are installed, never patched here";
  patches = import ./patches.nix { inherit pkgs definition; };
in if patches == [] then base else base.overrideAttrs (old: { patches = (old.patches or []) ++ patches; })
