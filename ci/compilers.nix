# Compiler choice is independent of linker choice. Add pins here, not in CI.
{
  apple-clang = { kind = "xcrun"; hosts = [ "macos" ]; scope = "smoke"; baseline = "apple-clang"; };
  llvm22-clang = {
    kind = "nix"; hosts = [ "linux" ]; scope = "smoke"; baseline = "apple-clang";
    nixpkgs = (import ../sdks.nix).nixpkgs;
    package = "llvmPackages_22.clang-unwrapped";
  };
}
