{ sdk, target }:
let
  registry = import ../sdks.nix;
  def = registry.candidates.${sdk};
  pkgs = (builtins.getFlake registry.nixpkgs).legacyPackages.x86_64-linux;
  asset = def.assets.${target};
  archive = pkgs.fetchurl { url = "https://github.com/${def.repo}/releases/download/${def.tag}/${asset.name}"; inherit (asset) sha256; };
  original = pkgs.runCommand "${sdk}-${target}-original" { nativeBuildInputs = with pkgs; [ gnutar gzip xz findutils coreutils ]; } ''
    mkdir extracted
    tar -xf ${archive} -C extracted
    if [ "${def.layout}" = find-unistd ]; then
      h=$(find extracted -path '*/usr/include/unistd.h' -print -quit)
      test -n "$h"
      root="''${h%/usr/include/unistd.h}"
    else
      root="extracted/${def.layout}"
    fi
    cp -a "$root" "$out"
  '';
  linked = if def.stage == "original" then original else pkgs.runCommand "${sdk}-${target}-retargeted" {
    nativeBuildInputs = with pkgs; [ bash gnused findutils coreutils ];
  } ''
    cp -a ${original} "$out"
    chmod -R u+w "$out"
    bash ${../scripts/retarget-sdk-stubs.sh} "$out/usr/lib"
  '';
in assert def.host == "linux" && builtins.elem target def.targets;
{ inherit original linked; }
