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
    llvm-integer = "SingleSource/UnitTests/Integer";
    llvm-setjmp = "SingleSource/UnitTests/SetjmpLongjmp";
    llvm-eh = "SingleSource/UnitTests/EH";
    llvm-cxx11 = "SingleSource/UnitTests/C++11";
    llvm-dhrystone = "SingleSource/Benchmarks/Dhrystone";
    llvm-bitbench = "MultiSource/Benchmarks/BitBench";
    llvm-linpack = "SingleSource/Benchmarks/Linpack";
    llvm-prolangs-c = "MultiSource/Benchmarks/Prolangs-C";
  };
in builtins.mapAttrs (_: subdirectory: base // { inherit subdirectory; }) directories // {
  llvm-float-scalino = base // { sdk = "scalino-ios"; subdirectory = directories.llvm-test-suite; };
  llvm-cxx11-scalino = base // { sdk = "scalino-ios"; subdirectory = directories.llvm-cxx11; };
  llvm-float-llvm21 = base // { compiler = "llvm21-clang"; linker = "llvm21-upstream"; subdirectory = directories.llvm-test-suite; };
  llvm-float-llvm23 = base // { compiler = "llvm23-clang"; linker = "llvm23-upstream"; subdirectory = directories.llvm-test-suite; };
  llvm-float-simulator = base // {
    sdk = "scalino-ios"; target = "simulator-arm64";
    triple = profile.targets.simulator-arm64; subdirectory = directories.llvm-test-suite;
  };
}
