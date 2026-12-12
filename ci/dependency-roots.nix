# Resolve only Linux toolchain dependencies selected in the same-attempt plan.
{ plan, inputs ? {}, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux }:
let
  registry = import ./registry.nix {};
  selected = builtins.filter (c: c.selected && c.host == "linux") plan.cases;
  sdkRoots = builtins.listToAttrs (map (c: {
    name = "sdk-" + c.sdk + "-" + c.target;
    value = builtins.attrValues (import ./sdk.nix { inherit (c) sdk target; inherit pkgs; });
  }) selected);
  roots = builtins.mapAttrs (id: _: [ (import ./compiler-package.nix { inherit id pkgs inputs; system = "x86_64-linux"; }) ]) registry.compilers
    // builtins.mapAttrs (id: _: [ (import ./linker-package.nix { inherit id pkgs; system = "x86_64-linux"; }) ]) registry.linkers
    // sdkRoots // {
      inspection-llvm = [ pkgs.llvmPackages_21.llvm ];
      worker-tools = with pkgs; [ coreutils gnutar jq python3 ];
    } // builtins.listToAttrs (map (c: { name = "lit-tools-" + c.source.inspectVersion; value = [ pkgs."llvmPackages_${c.source.inspectVersion}".llvm pkgs.python3Packages.lit ]; }) plan.regressionCases);
in builtins.listToAttrs (map (id: { name = id; value = roots.${id}; }) plan.dependencies)
