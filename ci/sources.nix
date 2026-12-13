# Native flake references supply immutable source and build-input identities.
let
  manifest = builtins.fromJSON (builtins.readFile ./source-lock.json);
  flakeInputs = (import ../flake.nix).inputs;
  corePins = builtins.mapAttrs (name: input:
    builtins.parseFlakeRef input.url // (manifest.git.${name} or {})
  ) flakeInputs;
  lock = manifest // { git = corePins; };
  uri = name: flakeInputs.${name}.url;
in {
  inherit lock uri flakeInputs;
  releaseAsset = pkgs: release: asset: pkgs.fetchurl {
    url = "https://github.com/${release.repo}/releases/download/${release.tag}/${asset.name}";
    inherit (asset) sha256;
  };
  llvmNixpkgs = version: lock.llvm.${version}.nixpkgs;
  llvmReleases = builtins.mapAttrs (_: v: v.version) lock.llvm;
  zigReleases = builtins.mapAttrs (version: release: { nixpkgs = "nixpkgs"; } // release // {
    package = "zig_0_" + version;
  }) lock.zig;
  sdkReleases = lock.sdk;
  distributions = lock.distributions;
}
