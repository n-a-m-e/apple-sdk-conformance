# Resolve only Linux toolchain dependencies selected in the same-attempt plan.
{ plan, inputs ? {}, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux }:
let
  packages = import ./packages.nix { inherit inputs pkgs; system = "x86_64-linux"; };
  selected = builtins.filter (c: c.selected && c.host == "linux") plan.cases;
  sdkRoots = builtins.listToAttrs (map (c: {
    name = "sdk-" + c.sdk + "-" + c.target;
    value = map (stage: packages."sdk-${c.sdk}-${c.target}-${stage}") [ "compiled" "linked" "original" ];
  }) selected);
  roots = builtins.mapAttrs (_: package: [ package ]) packages // sdkRoots // {
      worker-tools = with pkgs; [ coreutils gnutar jq python3 ];
    } // builtins.listToAttrs (map (c: { name = "lit-tools-" + c.source.inspectVersion; value = [ packages."lit-llvm-${c.source.inspectVersion}" packages.lit ]; }) plan.regressionCases);
in builtins.listToAttrs (map (id: { name = id; value = roots.${id}; }) plan.dependencies)
