# Experiment catalogs select compiler versions explicitly.
let
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
  # The driver prefix is part of the actual command, not extra metadata.
  driver = prefix: metadata: [ ([ "{compiler}" ] ++ prefix ++ [
    "-target" "{triple}" "-isysroot" "{sdk}" "{flags}"
  ] ++ metadata ++ [ "-c" "{source}" "-o" "{object}" ]) ];
  native = package: executable: {
    hosts = [ "linux" ];
    nixpkgs = "nixpkgs"; inherit package executable; compileSteps = driver [] [ "{metadataFlags}" ];
  };
  llvmCompiler = version: sources.llvmPackage version "clang-unwrapped" // {
    hosts = [ "linux" "macos" ]; executable = "clang";
    compileSteps = driver [] [ "{metadataFlags}" ]; driverProbeArgs = [ "-###" ];
    # Auxiliary archive/inspection tools are a dependency, not an
    # inference from the compiler's own version number.
    llvmToolsVersion = version;
  };
  assemblerTargets = {
    arm64 = { assemblerArch = "aarch64"; };
    x86_64 = { assemblerArch = "x86-64"; };
  };
  cproc = sourceKey: backend: {
    hosts = [ "linux" ]; inherit sourceKey;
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
  nasm = native "nasm" "nasm" // { architectures = [ "x86_64" ]; compileSteps = [[ "{compiler}" "-f" "macho64" "-o" "{object}" "{source}" ]]; };
  yasm = native "yasm" "yasm" // { architectures = [ "x86_64" ]; compileSteps = [[ "{compiler}" "-p" "gas" "-f" "macho64" "-o" "{object}" "{source}" ]]; };
  rsasm = {
    hosts = [ "linux" ]; sourceKey = "rsasm";
    executable = "rsasm";
    targetVariables = assemblerTargets;
    compileSteps = [[ "{compiler}" "-a" "{assemblerArch}" "-f" "macho" "-o" "{object}" "{source}" ]];
  };
  apple-clang = {
    hosts = [ "macos" ]; executable = "clang";
    # Native Apple Clang derives SDK metadata from its actual sysroot.
    compileSteps = driver [] []; driverProbeArgs = [ "-###" ];
  };
} // builtins.listToAttrs (map (version: {
  name = "zig" + version + "-cc";
  value = {
    inherit (sources.zigReleases.${version}) nixpkgs package release;
    hosts = [ "linux" ]; executable = "zig";
    compileSteps = driver [ "cc" ] [ "{metadataFlags}" ]; versionArgs = [ "version" ]; };
}) (builtins.attrNames sources.zigReleases)) // builtins.listToAttrs (map (version: {
  name = "llvm" + version + "-clang";
  value = llvmCompiler version;
}) versions)
