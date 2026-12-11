{ sdk, target, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux }:
let
  registry = import ../sdks.nix;
  def = (import ./registry.nix {}).sdks.${sdk};
  asset = def.assets.${target};
  archive = pkgs.fetchurl { url = "https://github.com/${def.repo}/releases/download/${def.tag}/${asset.name}"; inherit (asset) sha256; };
  original = pkgs.runCommand "${def.variantOf or sdk}-${target}-original" { nativeBuildInputs = with pkgs; [ gnutar gzip xz findutils coreutils ]; } ''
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
  patches = import ./patches.nix { inherit pkgs; definition = def; };
  patchBase = pkgs.stdenvNoCC.mkDerivation {
    name = "${sdk}-${target}-patched";
    src = original;
    dontConfigure = true; dontBuild = true; dontFixup = true;
    installPhase = ''mkdir -p "$out"; cp -a . "$out/"'';
  };
  compiled = if patches == [] then original else import ./package-overrides.nix { inherit pkgs; definition = def; base = patchBase; };
  linked = if (def.baseStage or def.stage) == "original" then compiled else pkgs.runCommand "${sdk}-${target}-retargeted" {
    nativeBuildInputs = with pkgs; [ bash gnused findutils coreutils ];
  } ''
    cp -a ${compiled} "$out"
    chmod -R u+w "$out"
    bash ${../scripts/retarget-sdk-stubs.sh} "$out/usr/lib"
  '';
in assert def.host == "linux" && builtins.elem target def.targets;
{ inherit original compiled linked; }
