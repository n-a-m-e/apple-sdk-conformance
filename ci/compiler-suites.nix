# Select directories from the pinned upstream CMake project, not individual tests.
let
  base = {
    sourceKey = "llvm-test-suite";
    sdk = "minidarwin-21";
    target = "device";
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
    llvm-cxx = { directories = cxx; };
    llvm-float = { directories = [ float ]; };
    llvm-applications-c = { directories = applications; };
    llvm-applications-cxx = { directories = cxxApplications; };
    llvm-architecture = { directories = architecture; };
    llvm-more-applications-c = { directories = moreApplications; };
    llvm-more-applications-cxx = { directories = moreCxx; };
    llvm-benchmarks-c = { directories = benchmarksC; };
    llvm-benchmarks-cxx = { directories = benchmarksCxx; };
    llvm-ctmark = { directories = [ "CTMark" ]; };
    llvm-threads = { directories = [ "SingleSource/UnitTests/Threads" ]; };
    llvm-optimizer = { directories = [
      "SingleSource/UnitTests/Vectorizer" "SingleSource/UnitTests/HashRecognize"
    ]; };
    llvm-multisource-unit = { directories = [
      "MultiSource/UnitTests/C++11" "MultiSource/UnitTests/Float"
    ]; };
    llvm-lto-off = { directories = [ float ]; flags = [ "-O2" ]; };
    llvm-lto-thin = { directories = [ float ]; flags = [ "-O2" "-flto=thin" ]; };
    llvm-lto-full = { directories = [ float ]; flags = [ "-O2" "-flto=full" ]; };
  };
in builtins.mapAttrs (_: definition: base // definition) ({
  llvm-c = { directories = c; };
  llvm-float-simulator = paired.llvm-float // {
    sdk = "scalino-ios"; target = "simulator-arm64";
  };
} // builtins.listToAttrs (map (version: {
  name = "llvm-float-llvm" + version;
  value = paired.llvm-float // {
    compiler = "llvm" + version + "-clang";
    linker = "llvm" + version + "-upstream";
  };
}) [ "21" "23" ]) // paired // builtins.listToAttrs (map (name: {
  name = name + "-scalino";
  value = paired.${name} // { sdk = "scalino-ios"; };
}) (builtins.attrNames paired)))
