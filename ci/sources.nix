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
  newest = release: versions: builtins.head (builtins.sort
    (a: b: builtins.compareVersions (release a) (release b) > 0) versions);
  zigSDKVersions = builtins.filter (v: lock.zig.${v} ? headers) (builtins.attrNames lock.zig);
  zigSDKName = v: "zig-darwin-0" + v;
in {
  inherit lock uri flakeInputs packageSet newest zigSDKVersions zigSDKName;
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
  newestLLVM = newest (v: lock.llvm.${v}.version) (builtins.attrNames lock.llvm);
  newestMiniDarwinSDK = "minidarwin-" + newest (v: v) (builtins.attrNames lock.sdk.minidarwin.versions);
  newestZigSDK = zigSDKName (newest (v: lock.zig.${v}.release) zigSDKVersions);
  zigReleases = builtins.mapAttrs (version: release: { nixpkgs = "nixpkgs"; } // release // {
    package = "zig_0_" + version;
  }) lock.zig;
  sdkReleases = lock.sdk;
  distributions = lock.distributions;
}
