# Experiment catalogs select compiler versions explicitly.
let
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
  native = package: executable: {
    hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = "nixpkgs"; inherit package executable; arguments = [];
  };
in {
  tinycc = native "tcc" "tcc";
  cproc = native "cproc" "cproc";
  nasm = native "nasm" "nasm";
  yasm = native "yasm" "yasm";
  apple-clang = { hosts = [ "macos" ]; baseline = "apple-clang"; executable = "clang"; arguments = []; };
} // builtins.listToAttrs (map (version: {
  name = "zig" + version + "-cc";
  value = { hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = "nixpkgs"; inherit (sources.zigReleases.${version}) package release;
    executable = "zig"; arguments = [ "cc" ]; };
}) (builtins.attrNames sources.zigReleases)) // builtins.listToAttrs (map (version: {
  name = "llvm" + version + "-clang";
  value = {
    hosts = [ "linux" ]; baseline = "apple-clang";
    nixpkgs = sources.llvmNixpkgs version;
    package = "llvmPackages_" + version + ".clang-unwrapped";
    inherit version;
    release = sources.llvmReleases.${version};
    executable = "clang"; arguments = [];
  };
}) versions)
