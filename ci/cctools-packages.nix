# Linux-host tools only. Reuse the original upstream revisions and build entry
# points. No SDK, reference object or application output enters these derivations.
{ pkgs, inputs }:
let
  source = name: inputs.${name}.outPath;
  common = {
    nativeBuildInputs = with pkgs; [
      llvmPackages_21.clang cmake ninja gnumake python3 pkg-config
      autoconf automake libtool bison flex perl git file which bash
    ];
    buildInputs = with pkgs; [ libuuid openssl zlib libxml2 libbsd ];
    dontUseCmakeConfigure = true;
    dontConfigure = true;
    CC = "clang";
    CXX = "clang++";
    JOBS = "2";
    NINJA = "1";
    CMAKE_POLICY_VERSION_MINIMUM = "3.5";
    LC_ALL = "C";
    TZ = "UTC";
  };
  tapi = pkgs.stdenv.mkDerivation (common // {
    pname = "conformance-libtapi";
    version = "1600.0.11.8";
    src = source "tapi";
    buildPhase = ''
      runHook preBuild
      export INSTALLPREFIX="$out"
      bash ./build.sh
      cmake --build build --target tapi --parallel "$JOBS"
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      export INSTALLPREFIX="$out"
      bash ./install.sh
      test -x "$out/bin/tapi"
      runHook postInstall
    '';
  });
  dispatch = pkgs.stdenv.mkDerivation (common // {
    pname = "conformance-libdispatch";
    version = "1.3";
    src = source "dispatch";
    buildPhase = ''
      runHook preBuild
      cmake -G Ninja -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$out" \
        -DCMAKE_C_COMPILER="${pkgs.llvmPackages_21.clang}/bin/clang" \
        -DCMAKE_CXX_COMPILER="${pkgs.llvmPackages_21.clang}/bin/clang++"
      grep -F 'CMAKE_C_COMPILER:STRING=${pkgs.llvmPackages_21.clang}/bin/clang' build/CMakeCache.txt || grep -F 'CMAKE_C_COMPILER:FILEPATH=${pkgs.llvmPackages_21.clang}/bin/clang' build/CMakeCache.txt
      cmake --build build --parallel "$JOBS"
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      cmake --install build
      runHook postInstall
    '';
  });
  classic = pkgs.stdenv.mkDerivation (common // {
    pname = "conformance-cctools";
    version = "956.6";
    src = source "cctools";
    postUnpack = ''sourceRoot="$sourceRoot/cctools"'';
    buildInputs = common.buildInputs ++ [ tapi dispatch ];
    dontConfigure = false;
    dontUseNinjaBuild = true;
    dontUseNinjaInstall = true;
    dontUseNinjaCheck = true;
    # Retain the original configure flags and compiler rather than changing
    # the tested toolchain while adopting the standard Autoconf phases.
    dontFixLibtool = true;
    dontDisableStatic = true;
    dontAddDisableDepTrack = true;
    CC = "${pkgs.llvmPackages_21.clang}/bin/clang";
    CXX = "${pkgs.llvmPackages_21.clang}/bin/clang++";
    configureFlags = [
      "--with-libtapi=${tapi}"
      "--with-libdispatch=${dispatch}"
      "--with-libblocksruntime=${dispatch}"
      "--target=aarch64-apple-darwin14"
    ];
    buildFlags = [ "-j2" ];
    postInstall = ''
      test -n "$(find -L "$out/bin" -maxdepth 1 -type f \( -name ld -o -name '*-ld' \) -print -quit)"
    '';
    passthru = { inherit tapi dispatch; };
  });
in {
  inherit tapi dispatch classic;
}
