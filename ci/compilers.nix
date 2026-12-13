# Experiment catalogs select compiler versions explicitly.
let
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
  # The driver prefix is part of the actual command, not extra metadata.
  driver = prefix: [[ "{compiler}" ] ++ prefix ++ [
    "-target" "{triple}" "-isysroot" "{sdk}" "{flags}" "{metadataFlags}"
    "-c" "{source}" "-o" "{object}"
  ]];
  native = package: executable: {
    hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = "nixpkgs"; inherit package executable; compileSteps = driver [];
  };
  assemblerTargets = {
    arm64 = { assemblerArch = "aarch64"; };
    x86_64 = { assemblerArch = "x86-64"; };
  };
  cproc = sourceKey: backend: {
    hosts = [ "linux" ]; baseline = "apple-clang"; inherit sourceKey;
    executable = "cproc-qbe";
    targetVariables = {
      arm64 = assemblerTargets.arm64 // { cprocTarget = "aarch64"; qbeTarget = "arm64_apple"; };
      x86_64 = assemblerTargets.x86_64 // { cprocTarget = "x86_64-sysv"; qbeTarget = "amd64_apple"; };
    };
    compileSteps = [
      [ "{compiler}" "-t" "{cprocTarget}" "-o" "evidence/main.qbe" "{source}" ]
      [ backend "-t" "{qbeTarget}" "-o" "evidence/main.s" "evidence/main.qbe" ]
      [ "rsasm" "-a" "{assemblerArch}" "-f" "macho" "-o" "{object}" "evidence/main.s" ]
    ];
  };
in {
  tinycc = native "tinycc" "tcc";
  cproc-qbe12 = cproc "cproc-qbe12" "qbe";
  cproc-qbe13 = cproc "cproc-qbe13" "qbe";
  cproc-qbego = cproc "cproc-qbego" "qbe-go";
  # Native assembler argument lists; the same original fixture is used on both hosts.
  nasm = native "nasm" "nasm" // { compileSteps = [[ "{compiler}" "-f" "macho64" "-o" "{object}" "{source}" ]]; };
  yasm = native "yasm" "yasm" // { compileSteps = [[ "{compiler}" "-p" "gas" "-f" "macho64" "-o" "{object}" "{source}" ]]; };
  rsasm = {
    hosts = [ "linux" ]; baseline = "apple-clang"; sourceKey = "rsasm";
    executable = "rsasm";
    targetVariables = assemblerTargets;
    compileSteps = [[ "{compiler}" "-a" "{assemblerArch}" "-f" "macho" "-o" "{object}" "{source}" ]];
  };
  apple-clang = { hosts = [ "macos" ]; baseline = "apple-clang"; executable = "clang"; compileSteps = driver []; };
} // builtins.listToAttrs (map (version: {
  name = "zig" + version + "-cc";
  value = { hosts = [ "linux" ]; baseline = "apple-clang";
    inherit (sources.zigReleases.${version}) nixpkgs package release;
    executable = "zig"; compileSteps = driver [ "cc" ]; };
}) (builtins.attrNames sources.zigReleases)) // builtins.listToAttrs (map (version: {
  name = "llvm" + version + "-clang";
  value = {
    hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = sources.llvmNixpkgs version;
    package = "llvmPackages_" + version + ".clang-unwrapped";
    inherit version;
    release = sources.llvmReleases.${version};
    executable = "clang"; compileSteps = driver [];
  };
}) versions)
