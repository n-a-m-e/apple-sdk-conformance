# Linux-host tools only. Reuse the original upstream revisions and build entry
# points. No SDK, reference object or application output enters these derivations.
{ pkgs, inputs, sourceKey ? "cctools", version ? "956.6" }:
let
  source = name: inputs.${name}.outPath;
  clang = pkgs.llvmPackages_21.clang;
  common = {
    nativeBuildInputs = with pkgs; [
      clang gnumake python3 pkg-config
      autoconf automake libtool bison flex perl git file which bash
    ];
    buildInputs = with pkgs; [ libuuid openssl zlib libxml2 libbsd ];
    CC = "clang";
    CXX = "clang++";
    LC_ALL = "C";
    TZ = "UTC";
  };
  cmakeInputs = {
    nativeBuildInputs = common.nativeBuildInputs ++ [ pkgs.cmake pkgs.ninja ];
    CMAKE_POLICY_VERSION_MINIMUM = "3.5";
  };
  tapi = pkgs.stdenv.mkDerivation (common // cmakeInputs // {
    pname = "conformance-libtapi";
    version = "1600.0.11.8";
    src = source "tapi";
    dontUseCmakeConfigure = true;
    dontConfigure = true;
    JOBS = "2";
    NINJA = "1";
    buildPhase = ''
      runHook preBuild
      INSTALLPREFIX="$out" bash ./build.sh
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      INSTALLPREFIX="$out" bash ./install.sh
      runHook postInstall
    '';
  });
  dispatch = pkgs.stdenv.mkDerivation (common // cmakeInputs // {
    pname = "conformance-libdispatch";
    version = "1.3";
    src = source "dispatch";
    cmakeFlags = [
      "-DCMAKE_C_COMPILER=${clang}/bin/clang"
      "-DCMAKE_CXX_COMPILER=${clang}/bin/clang++"
    ];
    ninjaFlags = [ "-j2" ];
  });
  classic = pkgs.stdenv.mkDerivation (common // {
    pname = "conformance-cctools";
    inherit version;
    src = source sourceKey;
    postUnpack = ''sourceRoot="$sourceRoot/cctools"'';
    buildInputs = common.buildInputs ++ [ tapi dispatch ];
    # Retain the original configure flags and compiler rather than changing
    # the tested toolchain while adopting the standard Autoconf phases.
    dontFixLibtool = true;
    dontDisableStatic = true;
    dontAddDisableDepTrack = true;
    CC = "${clang}/bin/clang";
    CXX = "${clang}/bin/clang++";
    configureFlags = [
      "--with-libtapi=${tapi}"
      "--with-libdispatch=${dispatch}"
      "--with-libblocksruntime=${dispatch}"
      "--target=aarch64-apple-darwin14"
      "--program-prefix=aarch64-apple-darwin14-"
    ];
    buildFlags = [ "-j2" ];
    postInstall = ''test -x "$out/bin/aarch64-apple-darwin14-ld"'';
  });
in classic
