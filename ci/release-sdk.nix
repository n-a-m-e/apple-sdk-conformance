# Original upstream SDK only. No compiler objects, reference inputs or
# retargeting of these SDKs is performed by this derivation.
{ sdk }:
let
  definition = (import ./release-sdk-sources.nix).${sdk};
  pkgs = (builtins.getFlake (import ../sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
  archive = pkgs.fetchurl {
    url = "https://github.com/${definition.repo}/releases/download/${definition.tag}/${definition.name}";
    inherit (definition) sha256;
  };
  original = pkgs.runCommand "${sdk}-original-sdk" {
    nativeBuildInputs = with pkgs; [ gnutar gzip xz findutils coreutils ];
    inherit (definition) layout;
  } ''
    mkdir extracted
    tar -xf ${archive} -C extracted
    if [ "$layout" = find-unistd ]; then
      h=$(find extracted -path '*/usr/include/unistd.h' -print -quit)
      test -n "$h"
      root="''${h%/usr/include/unistd.h}"
    else
      root="extracted/$layout"
    fi
    test -d "$root"
    cp -a "$root" "$out"
  '';
in { inherit definition archive original; }
