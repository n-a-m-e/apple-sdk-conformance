# Only original public MiniDarwin release inputs, pinned by existing registry.
# No reference binary, SDK exports from another SDK, or application output.
{ arch }:
let
  registry = import ../sdks.nix;
  pkgs = (builtins.getFlake registry.nixpkgs).legacyPackages.x86_64-linux;
  sdk = registry.candidates.minidarwin;
  asset = sdk.releaseAssets.${arch};
  archive = pkgs.fetchurl {
    url = "https://github.com/${sdk.releaseRepository}/releases/download/${sdk.release}/${asset.name}";
    sha256 = asset.sha256;
  };
  original = pkgs.runCommand "minidarwin-original-${arch}" {
    nativeBuildInputs = [ pkgs.gnutar pkgs.gzip pkgs.findutils pkgs.coreutils ];
  } ''
    mkdir extracted
    tar -xf ${archive} -C extracted
    h=$(find extracted -path '*/usr/include/unistd.h' -print -quit)
    test -n "$h"
    root="''${h%/usr/include/unistd.h}"
    cp -a "$root" "$out"
  '';
  retargeted = pkgs.runCommand "minidarwin-retargeted-${arch}" {
    nativeBuildInputs = [ pkgs.gnused pkgs.findutils pkgs.coreutils pkgs.bash ];
  } ''
    cp -a ${original} "$out"
    chmod -R u+w "$out"
    bash ${../scripts/retarget-sdk-stubs.sh} "$out/usr/lib"
  '';
in
assert builtins.elem arch [ "arm64" "x86_64" ];
{ inherit archive original retargeted; inherit (asset) sha256 name; }
