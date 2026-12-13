# Select directories from the pinned upstream CMake project, not individual tests.
let
  base = {
    sourceKey = "llvm-test-suite";
    sdk = "minidarwin-21";
    target = "device";
    processor = "aarch64";
    architecture = "AArch64";
    endian = "little";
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
  # Keep paired controls identical except for the selected SDK.
  paired = {
    llvm-cxx = base // { directories = cxx; };
    llvm-float = base // { directories = [ float ]; };
    llvm-applications-c = base // { directories = applications; };
    llvm-applications-cxx = base // { directories = cxxApplications; };
    llvm-architecture = base // { directories = architecture; };
    llvm-more-applications-c = base // { directories = moreApplications; };
    llvm-more-applications-cxx = base // { directories = moreCxx; };
    llvm-benchmarks-c = base // { directories = benchmarksC; };
    llvm-benchmarks-cxx = base // { directories = benchmarksCxx; };
    llvm-ctmark = base // { directories = [ "CTMark" ]; };
    llvm-threads = base // { directories = [ "SingleSource/UnitTests/Threads" ]; };
    llvm-optimizer = base // { directories = [
      "SingleSource/UnitTests/Vectorizer" "SingleSource/UnitTests/HashRecognize"
    ]; };
    llvm-multisource-unit = base // { directories = [
      "MultiSource/UnitTests/C++11" "MultiSource/UnitTests/Float"
    ]; };
    llvm-lto-off = base // { directories = [ float ]; flags = [ "-O2" ]; };
    llvm-lto-thin = base // { directories = [ float ]; flags = [ "-O2" "-flto=thin" ]; };
    llvm-lto-full = base // { directories = [ float ]; flags = [ "-O2" "-flto=full" ]; };
  };
in {
  llvm-c = base // { directories = c; };
  llvm-float-llvm21 = base // { compiler = "llvm21-clang"; linker = "llvm21-upstream"; directories = [ float ]; };
  llvm-float-llvm23 = base // { compiler = "llvm23-clang"; linker = "llvm23-upstream"; directories = [ float ]; };
  llvm-float-simulator = base // {
    sdk = "scalino-ios"; target = "simulator-arm64";
    directories = [ float ];
  };
} // paired // builtins.listToAttrs (map (name: {
  name = name + "-scalino";
  value = paired.${name} // { sdk = "scalino-ios"; };
}) (builtins.attrNames paired))
