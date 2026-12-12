# Select directories from the pinned upstream CMake project, not individual tests.
let
  sources = import ./sources.nix;
  profile = (import ../minimal-build-profiles.nix).handmade;
  base = {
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
  };
  directories = {
    llvm-test-suite = "SingleSource/UnitTests/Float";
    llvm-signless = "SingleSource/UnitTests/SignlessTypes";
    llvm-cxx11 = "SingleSource/UnitTests/C++11";
    llvm-dhrystone = "SingleSource/Benchmarks/Dhrystone";
    llvm-bitbench = "MultiSource/Benchmarks/BitBench";
  };
in builtins.mapAttrs (_: subdirectory: base // { inherit subdirectory; }) directories // {
  llvm-float-scalino = base // { sdk = "scalino-ios"; subdirectory = directories.llvm-test-suite; };
  llvm-float-simulator = base // {
    sdk = "scalino-ios"; target = "simulator-arm64";
    triple = profile.targets.simulator-arm64; subdirectory = directories.llvm-test-suite;
  };
}
