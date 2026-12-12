# Alternate compilers are focused-only: adding one never expands routine scopes.
let
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
in {
  apple-clang = { kind = "xcrun"; hosts = [ "macos" ]; scope = "smoke"; baseline = "apple-clang"; };
} // builtins.listToAttrs (map (version: {
  name = "llvm" + version + "-clang";
  value = {
    kind = "nix"; hosts = [ "linux" ]; scope = "smoke"; baseline = "apple-clang";
    nixpkgs = sources.llvmNixpkgs version;
    package = "llvmPackages_" + version + ".clang-unwrapped";
    focusedOnly = version != "22";
  };
}) versions)
