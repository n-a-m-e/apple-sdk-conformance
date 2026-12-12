{ sdk, target, def, inputs ? {}, isimDistribution ? null, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux }:
let
  asset = def.assets.${target};
  pinned = (import ./sources.nix).sdkReleases.isim;
  archive = pkgs.fetchurl { url = "https://github.com/${def.repo}/releases/download/${def.tag}/${asset.name}"; inherit (asset) sha256; };
  original = if def.kind == "assembled" then import ./sdk-source.nix { inherit pkgs sdk target inputs; definition = def; }
    else if isimDistribution != null && def.repo == pinned.repo && def.tag == pinned.tag
      && target == "simulator" && asset == pinned.assets.simulator
      && def.assembly == { kind = "archive"; root = "isim-0.36.0-linux-x86_64/sdk"; } then import ./sdk-assembly.nix {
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
  linked = if def.stage == "original" then compiled else import ./sdk-retarget.nix { inherit pkgs sdk target compiled; definition = def; };
in assert def.host == "linux" && builtins.elem target def.targets;
assert builtins.elem def.stage [ "original" "retargeted" ];
linked
