# Experiment catalogs select compiler versions explicitly.
let
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
in {
  apple-clang = { kind = "xcrun"; hosts = [ "macos" ]; baseline = "apple-clang"; };
  # Use the existing Nixpkgs Zig packages and their native cc subcommand.
  zig16-cc = { kind = "nix"; hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = sources.nixpkgs; package = "zig_0_16"; executable = "zig"; arguments = [ "cc" ]; };
  zig17-cc = { kind = "nix"; hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = sources.nixpkgs; package = "zig_0_17"; executable = "zig"; arguments = [ "cc" ]; };
} // builtins.listToAttrs (map (version: {
  name = "llvm" + version + "-clang";
  value = {
    kind = "nix"; hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = sources.llvmNixpkgs version;
    package = "llvmPackages_" + version + ".clang-unwrapped";
  };
}) versions)
