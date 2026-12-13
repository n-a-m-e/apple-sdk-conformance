# Experiment catalogs select compiler versions explicitly.
let
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
in {
  apple-clang = { kind = "xcrun"; hosts = [ "macos" ]; baseline = "apple-clang"; executable = "clang"; arguments = []; };
} // builtins.listToAttrs (map (version: {
  name = "zig" + version + "-cc";
  value = { kind = "nix"; hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = "nixpkgs"; package = "zig_0_" + version;
    executable = "zig"; arguments = [ "cc" ]; };
}) [ "14" "15" "16" "17" ]) // builtins.listToAttrs (map (version: {
  name = "llvm" + version + "-clang";
  value = {
    kind = "nix"; hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = sources.llvmNixpkgs version;
    package = "llvmPackages_" + version + ".clang-unwrapped";
    inherit version;
    release = sources.llvmReleases.${version};
    executable = "clang"; arguments = [];
  };
}) versions)
