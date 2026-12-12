# Experiment catalogs select compiler versions explicitly.
let
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
in {
  apple-clang = { kind = "xcrun"; hosts = [ "macos" ]; baseline = "apple-clang"; };
} // builtins.listToAttrs (map (version: {
  name = "llvm" + version + "-clang";
  value = {
    kind = "nix"; hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = sources.llvmNixpkgs version;
    package = "llvmPackages_" + version + ".clang-unwrapped";
  };
}) versions)
