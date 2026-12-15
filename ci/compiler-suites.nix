# Select directories from the pinned upstream CMake project, not individual tests.
let
  base = {
    kind = "compiler-suite";
    sourceKey = "llvm-test-suite";
    compilerExecutables = [ "clang" ];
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
  fixtures = {
    llvm-c = { directories = c; };
    llvm-cxx = { directories = cxx; };
    llvm-float = { directories = [ float ]; };
    llvm-applications-c = { directories = applications; };
    llvm-applications-cxx = { directories = cxxApplications; };
    llvm-architecture = { directories = architecture; };
    llvm-more-applications-c = { directories = moreApplications; };
    llvm-more-applications-cxx = { directories = moreCxx; };
    # Native C++14 code generator, with its original input files.
    llvm-kimwitu = { directories = [ "MultiSource/Applications/kimwitu++" ]; };
    # Original multi-file Java class-file decompiler, compiled as C.
    llvm-hbd = { directories = [ "MultiSource/Applications/hbd" ]; };
    # Original Scheme interpreter with its native Unix feature flags.
    llvm-siod = { directories = [ "MultiSource/Applications/siod" ]; };
    # Original parser generator with its checked-in grammar implementation.
    llvm-dparser = { directories = [ "MultiSource/Applications/d" ]; };
    # Original H.264 reference encoder and decoder, with native subdirectory targets.
    llvm-jm = { directories = [ "MultiSource/Applications/JM" ]; };
    llvm-benchmarks-c = { directories = benchmarksC; };
    llvm-benchmarks-cxx = { directories = benchmarksCxx; };
    # Original codec encoder and decoder, discovered by CMake below ALAC.
    llvm-alac = { directories = [ "MultiSource/Applications/ALAC" ]; };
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
in builtins.mapAttrs (_: definition: base // definition) fixtures
