# Native flake references supply immutable source and build-input identities.
let
  manifest = builtins.fromJSON (builtins.readFile ./source-lock.json);
  flakeInputs = (import ../flake.nix).inputs;
  corePins = builtins.mapAttrs (name: input:
    builtins.parseFlakeRef input.url // (manifest.git.${name} or {})
  ) flakeInputs;
  lock = manifest // { git = corePins; };
  uri = name: flakeInputs.${name}.url;
  packageSet = pkgs: inputs: name: if name == "nixpkgs" then pkgs
    else inputs.${name}.legacyPackages.${pkgs.system};
in {
  inherit lock uri flakeInputs packageSet;
  releaseAsset = pkgs: release: asset: pkgs.fetchurl {
    url = "https://github.com/${release.repo}/releases/download/${release.tag}/${asset.name}";
    inherit (asset) sha256;
  };
  # One resolver for native packages from pinned flake package sets.
  packageFrom = pkgs: inputs: definition:
    let
      package = pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package)
        (packageSet pkgs inputs (definition.nixpkgs or definition.sourceKey));
    in assert !(definition ? release) || package.version == definition.release; package;
  # One native package definition for every member of a pinned LLVM release.
  llvmPackage = version: name: {
    inherit version;
    inherit (lock.llvm.${version}) nixpkgs;
    release = lock.llvm.${version}.version;
    package = "llvmPackages_" + version + "." + name;
  };
  llvmReleases = builtins.mapAttrs (_: v: v.version) lock.llvm;
  # Numeric release ordering, not lexicographic attribute order.
  newestLLVM = builtins.head (builtins.sort
    (a: b: builtins.compareVersions lock.llvm.${a}.version lock.llvm.${b}.version > 0)
    (builtins.attrNames lock.llvm));
  zigReleases = builtins.mapAttrs (version: release: { nixpkgs = "nixpkgs"; } // release // {
    package = "zig_0_" + version;
  }) lock.zig;
  sdkReleases = lock.sdk;
  distributions = lock.distributions;
}
