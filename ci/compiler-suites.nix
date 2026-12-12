# Upstream build-system selections, not locally maintained test implementations.
let
  sources = import ./sources.nix;
  profile = (import ../minimal-build-profiles.nix).handmade;
in {
  llvm-test-suite = {
    sourceKey = "llvm-test-suite";
    uri = sources.uri "llvm-test-suite";
    litSourceKey = (import ./lit-suite.nix).matching."22".sourceKey;
    lit = (import ./lit-suite.nix).matching."22".uri;
    sdk = "minidarwin";
    target = "device";
    triple = profile.targets.device;
    processor = "aarch64";
    architecture = "AArch64";
    endian = "little";
    inspectVersion = "22";
    compiler = "llvm22-clang";
    linker = "llvm22-upstream";
    subdirectory = "SingleSource/UnitTests/Float";
  };
}
