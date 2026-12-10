# Upstream portable tool sources; no SDK or proprietary binary dependency.
let
  pkgs = (builtins.getFlake (import ./sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
in {
  sources = {
    cctools = "github:tpoechtrager/cctools-port/ef969083aecf77dee1814d6961a06b88af23edef";
    tapi = "github:tpoechtrager/apple-libtapi/2a5705470a92691520fa2ff589482ea6c4039740";
    dispatch = "github:tpoechtrager/apple-libdispatch/75d416fbffb9ef05e94559d193917ffb007c6f0d";
  };
  classicSources = {
    # Actual release version recorded by the native classic linker.
    cctools = "github:tpoechtrager/cctools-port/c6fff8497ce090bd74dd1fdf71d59c02593223c9";
    tapi = "github:tpoechtrager/apple-libtapi/2a5705470a92691520fa2ff589482ea6c4039740";
    dispatch = "github:tpoechtrager/apple-libdispatch/75d416fbffb9ef05e94559d193917ffb007c6f0d";
  };
  shell = pkgs.mkShell {
    nativeBuildInputs = with pkgs; [
      llvmPackages_21.clang cmake ninja gnumake python3 pkg-config
      autoconf automake libtool bison flex perl git file which bash
    ];
    buildInputs = with pkgs; [ libuuid openssl zlib libxml2 libbsd ];
  };
}
