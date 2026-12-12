{ sdk, target, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux }:
let
  registry = import ../sdks.nix;
  def = (import ./registry.nix {}).sdks.${sdk};
  asset = def.assets.${target};
  archive = pkgs.fetchurl { url = "https://github.com/${def.repo}/releases/download/${def.tag}/${asset.name}"; inherit (asset) sha256; };
  original = if def.kind == "assembled" then import ./sdk-source.nix { inherit pkgs sdk target; definition = def; } else import ./sdk-assembly.nix {
    inherit pkgs;
    name = "${def.variantOf or sdk}-${target}-original";
    assembly = def.assembly;
    source = archive;
  };
  patches = import ./patches.nix { inherit pkgs; definition = def; };
  patchBase = pkgs.stdenvNoCC.mkDerivation {
    name = "${sdk}-${target}-patched";
    src = original;
    dontConfigure = true; dontBuild = true; dontFixup = true;
    installPhase = ''mkdir -p "$out"; cp -a . "$out/"'';
  };
  compiled = if patches == [] then original else import ./package-overrides.nix { inherit pkgs; definition = def; base = patchBase; };
  linked = if (def.baseStage or def.stage) == "original" then compiled else import ./sdk-retarget.nix { inherit pkgs sdk target compiled; definition = def; };
in assert def.host == "linux" && builtins.elem target def.targets;
{ inherit original compiled linked; }
