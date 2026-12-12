{ sdk, target, def, inputs ? {}, isimDistribution ? null, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux }:
let
  asset = def.assets.${target};
  archive = pkgs.fetchurl { url = "https://github.com/${def.repo}/releases/download/${def.tag}/${asset.name}"; inherit (asset) sha256; };
  original = if def.kind == "assembled" then import ./sdk-source.nix { inherit pkgs sdk target inputs; definition = def; }
    else if (def.variantOf or sdk) == "isim" && isimDistribution != null then import ./sdk-assembly.nix {
      inherit pkgs; name = "isim-${target}-original";
      assembly = { kind = "tree"; root = "sdk"; };
      source = isimDistribution;
    } else import ./sdk-assembly.nix {
    inherit pkgs;
    name = "${def.variantOf or sdk}-${target}-original";
    assembly = def.assembly;
    source = archive;
  };
  patches = import ./patches.nix { inherit pkgs; definition = def; };
  compiled = if patches == [] then original else pkgs.applyPatches {
    name = "${sdk}-${target}-patched";
    src = original;
    inherit patches;
    # Retain cacheability for dependency-only Hestia builds.
    allowSubstitutes = true;
    preferLocalBuild = false;
    installPhase = ''mkdir -p "$out"; cp -a . "$out/"'';
  };
  linked = if (def.baseStage or def.stage) == "original" then compiled else import ./sdk-retarget.nix { inherit pkgs sdk target compiled; definition = def; };
in assert def.host == "linux" && builtins.elem target def.targets;
linked
