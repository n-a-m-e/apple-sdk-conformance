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
    flags = [];
  };
  float = "SingleSource/UnitTests/Float";
  cxx = [ "SingleSource/UnitTests/C++11" "SingleSource/UnitTests/EH" ];
  c = [
    float "SingleSource/UnitTests/SignlessTypes" "SingleSource/UnitTests/Integer"
    "SingleSource/UnitTests/SetjmpLongjmp" "SingleSource/Benchmarks/Dhrystone"
    "MultiSource/Benchmarks/BitBench" "SingleSource/Benchmarks/Linpack"
    "MultiSource/Benchmarks/Prolangs-C"
  ];
  applications = [
    "MultiSource/Applications/sgefa"
    "MultiSource/Applications/oggenc"
    "MultiSource/Applications/spiff"
    "MultiSource/Applications/lemon"
  ];
  cxxApplications = [
    "MultiSource/Applications/lambda-0.1.3"
    "MultiSource/Applications/minisat"
  ];
  architecture = map (name: "SingleSource/UnitTests/" + name) [ "AArch64" "Vector" "Matrix" ];
  moreApplications = map (name: "MultiSource/Applications/" + name) [ "Burg" "aha" "viterbi" "treecc" ];
  moreCxx = [ "MultiSource/Applications/hexxagon" ];
  benchmarksC = map (name: "SingleSource/Benchmarks/" + name) [ "Stanford" "Shootout" ];
  benchmarksCxx = map (name: "SingleSource/Benchmarks/" + name) [ "Adobe-C++" "SmallPT" ];
in {
  llvm-c = base // { directories = c; };
  llvm-cxx = base // { directories = cxx; };
  llvm-float = base // { directories = [ float ]; };
  llvm-float-scalino = base // { sdk = "scalino-ios"; directories = [ float ]; };
  llvm-cxx-scalino = base // { sdk = "scalino-ios"; directories = cxx; };
  llvm-float-llvm21 = base // { compiler = "llvm21-clang"; linker = "llvm21-upstream"; directories = [ float ]; };
  llvm-float-llvm23 = base // { compiler = "llvm23-clang"; linker = "llvm23-upstream"; directories = [ float ]; };
  llvm-applications-c = base // { directories = applications; };
  llvm-applications-c-scalino = base // { sdk = "scalino-ios"; directories = applications; };
  llvm-applications-cxx = base // { directories = cxxApplications; };
  llvm-applications-cxx-scalino = base // { sdk = "scalino-ios"; directories = cxxApplications; };
  llvm-architecture = base // { directories = architecture; };
  llvm-architecture-scalino = base // { sdk = "scalino-ios"; directories = architecture; };
  llvm-more-applications-c = base // { directories = moreApplications; };
  llvm-more-applications-c-scalino = base // { sdk = "scalino-ios"; directories = moreApplications; };
  llvm-more-applications-cxx = base // { directories = moreCxx; };
  llvm-more-applications-cxx-scalino = base // { sdk = "scalino-ios"; directories = moreCxx; };
  llvm-lto-off = base // { directories = [ float ]; flags = [ "-O2" ]; };
  llvm-lto-thin = base // { directories = [ float ]; flags = [ "-O2" "-flto=thin" ]; };
  llvm-lto-full = base // { directories = [ float ]; flags = [ "-O2" "-flto=full" ]; };
  llvm-lto-off-scalino = base // { sdk = "scalino-ios"; directories = [ float ]; flags = [ "-O2" ]; };
  llvm-lto-thin-scalino = base // { sdk = "scalino-ios"; directories = [ float ]; flags = [ "-O2" "-flto=thin" ]; };
  llvm-lto-full-scalino = base // { sdk = "scalino-ios"; directories = [ float ]; flags = [ "-O2" "-flto=full" ]; };
  llvm-benchmarks-c = base // { directories = benchmarksC; };
  llvm-benchmarks-cxx = base // { directories = benchmarksCxx; };
  llvm-benchmarks-c-scalino = base // { sdk = "scalino-ios"; directories = benchmarksC; };
  llvm-benchmarks-cxx-scalino = base // { sdk = "scalino-ios"; directories = benchmarksCxx; };
  llvm-float-simulator = base // {
    sdk = "scalino-ios"; target = "simulator-arm64";
    triple = profile.targets.simulator-arm64; directories = [ float ];
  };
}
