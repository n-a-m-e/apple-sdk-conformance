# Upstream portable tool sources; no SDK or proprietary binary dependency.
let
  pkgs = (builtins.getFlake (import ./sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
in {
  sources = {
    cctools = (import ./ci/sources.nix).cctools.current;
    tapi = (import ./ci/sources.nix).cctools.tapi;
    dispatch = (import ./ci/sources.nix).cctools.dispatch;
  };
  classicSources = {
    # Actual release version recorded by the native classic linker.
    cctools = (import ./ci/sources.nix).cctools.classic;
    tapi = (import ./ci/sources.nix).cctools.tapi;
    dispatch = (import ./ci/sources.nix).cctools.dispatch;
  };
  shell = pkgs.mkShell {
    nativeBuildInputs = with pkgs; [
      llvmPackages_21.clang cmake ninja gnumake python3 pkg-config
      autoconf automake libtool bison flex perl git file which bash
    ];
    buildInputs = with pkgs; [ libuuid openssl zlib libxml2 libbsd ];
  };
}
