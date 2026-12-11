# Resolve only Linux toolchain dependencies selected in the same-attempt plan.
{ plan }:
let
  registry = import ./registry.nix {};
  pkgs = (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux;
  selected = builtins.filter (c: c.selected && c.host == "linux") plan.cases;
  sdkRoots = builtins.listToAttrs (map (c: {
    name = "sdk-" + c.sdk + "-" + c.target;
    value = builtins.attrValues (import ./sdk.nix { inherit (c) sdk target; inherit pkgs; });
  }) selected);
  roots = builtins.mapAttrs (id: _: [ (import ./compiler-package.nix { inherit id pkgs; system = "x86_64-linux"; }) ]) registry.compilers
    // builtins.mapAttrs (id: _: [ (import ./linker-package.nix { inherit id pkgs; system = "x86_64-linux"; }) ]) registry.linkers
    // sdkRoots // {
      inspection-llvm = [ pkgs.llvmPackages_21.llvm ];
      worker-tools = with pkgs; [ coreutils gnutar jq python3 ];
      lit-tools = [ pkgs.llvmPackages_18.llvm pkgs.python3Packages.lit ];
    };
in builtins.listToAttrs (map (id: { name = id; value = roots.${id}; }) plan.dependencies)
