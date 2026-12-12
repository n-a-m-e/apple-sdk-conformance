# Upstream build-system selections, not locally maintained test implementations.
let
  sources = import ./sources.nix;
  profile = (import ../minimal-build-profiles.nix).handmade;
in {
  llvm-test-suite = {
    uri = sources.uri "llvm-test-suite";
    lit = (import ./lit-suite.nix).matching."22".uri;
    sdk = "minidarwin";
    target = "device";
    triple = profile.targets.device;
    compiler = "llvm22-clang";
    linker = "llvm22-upstream";
    subdirectory = "SingleSource/UnitTests/Float";
    buildTarget = "classify";
    executable = "SingleSource/UnitTests/Float/classify";
  };
}
