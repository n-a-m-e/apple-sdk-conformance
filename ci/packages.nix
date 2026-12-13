# One native package set for flake outputs, workers and dependency matrices.
{ system ? builtins.currentSystem
, inputs
, registry ? import ./registry.nix {}
, pkgs ? inputs.nixpkgs.legacyPackages.${system}
}:
let
  inherit (pkgs.lib) filterAttrs;
  # Native Nix environments replace repeated workflow package lists.
  commonTools = with pkgs; [ bash coreutils gnutar jq python3 findutils gnugrep gnused diffutils ];
  environment = name: paths: pkgs.buildEnv {
    inherit name paths;
    pathsToLink = [ "/bin" ];
    derivationArgs = {
      allowSubstitutes = true;
      preferLocalBuild = false;
    };
  };
  linux = system == "x86_64-linux";
  sources = import ./sources.nix;
  # A native Nix linkFarm exposes the pinned source as a dependency closure
  # without copying it. Hestia can distribute that closure using its matrix.
  # A distribution can supply tools and an SDK from the same extraction.
  distributionPackages = builtins.mapAttrs (name: release:
    import ./sdk-assembly.nix {
      inherit pkgs name;
      assembly = { kind = "archive"; inherit (release) root; };
      source = sources.releaseAsset pkgs release release.asset;
    }) sources.distributions;
  sourcePackages = pkgs.lib.mapAttrs' (key: _:
    pkgs.lib.nameValuePair ("source-" + key)
      ((pkgs.linkFarm ("conformance-source-" + key) {
        source = inputs.${key}.outPath;
      }).overrideAttrs (_: { preferLocalBuild = false; allowSubstitutes = true; }))
  ) (filterAttrs (_: input: !(input.flake or true)) sources.flakeInputs);
  # Select native packages directly; retain only actual custom build recipes.
  packageSet = name: if name == "nixpkgs" then pkgs
    else inputs.${name}.legacyPackages.${system};
  # Both registered compilers and packaged linkers select the original Nixpkgs
  # derivation by its declared attribute path.
  nativePackages = builtins.mapAttrs (_: definition:
    let base = pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package)
      (packageSet definition.nixpkgs);
    in assert !(definition ? release) || base.version == definition.release;
    import ./package-overrides.nix { inherit pkgs definition base; })
    (filterAttrs (_: d: d ? package) (registry.compilers // registry.linkers));
  mold = import ./mold-package.nix {
    inherit pkgs;
    source = inputs.mold;
  };
  classic = (import ./cctools-packages.nix { inherit pkgs inputs; }).classic;
  customLinkers = {
    inherit mold;
    mold-main = import ./mold-package.nix { inherit pkgs; source = inputs.mold-main; };
    cctools = classic;
  };
  linkerPackages = builtins.mapAttrs (_: definition:
    import ./package-overrides.nix { inherit pkgs definition; base = customLinkers.${definition.sourceKey or definition.kind}; })
    (filterAttrs (_: d: builtins.hasAttr (d.sourceKey or d.kind) customLinkers) registry.linkers);
  sdkPackages = builtins.listToAttrs (builtins.concatMap (sdk:
    builtins.concatMap (target:
      [{ name = "sdk-" + sdk + "-" + target; value = import ./sdk.nix { inherit sdk target pkgs inputs distributionPackages; def = registry.sdks.${sdk}; }; }]
    ) registry.sdks.${sdk}.targets
  ) (builtins.attrNames (filterAttrs (_: d: d.host == "linux") registry.sdks)));
  suite = import ./lit-suite.nix;
  llvmFor = version: (packageSet (sources.llvmNixpkgs version))."llvmPackages_${version}";
  llvmTools = builtins.listToAttrs (map (version: {
    name = "lit-llvm-" + version;
    value = (llvmFor version).llvm;
  }) suite.versions);
  # Reuse native package build inputs to generate the original upstream test sites.
  sitePackages = builtins.listToAttrs (builtins.concatMap (version:
    let
      llvm = llvmFor version;
      tblgen = llvm.tblgen or llvm.llvm;
      shell = project: {
        name = project + "-site-shell-" + version;
        value = pkgs.mkShell {
          inputsFrom = [ llvm.${if project == "clang" then "clang-unwrapped" else project} ]
            ++ pkgs.lib.optional (project == "clang") llvm.llvm;
          packages = commonTools ++ [ pkgs.cmake pkgs.ninja llvm.llvm.dev tblgen ]
            ++ pkgs.lib.optional (project == "clang") pkgs.perl;
        };
      };
    in [ (shell "lld") { name = "llvm-tblgen-" + version; value = tblgen; } ]
      ++ map shell (pkgs.lib.optionals (builtins.elem version suite.compilerSiteVersions) [ "llvm" "clang" ])
  ) suite.versions);

in
{
  worker-tools = environment "conformance-worker-tools" (commonTools ++ [ pkgs.cmake pkgs.ninja pkgs.gnumake pkgs.perl ]);
  verify-tools = environment "conformance-verify-tools" (with pkgs; [ python3 diffutils llvmPackages_21.llvm file ]);
} // sourcePackages // (if linux then llvmTools // nativePackages // linkerPackages // sdkPackages // sitePackages // distributionPackages // {
  inherit (pkgs) nix-eval-jobs actionlint zizmor diffoscope;
  # Pinned Nixpkgs already builds Swift 6.2.4 as its stage-2 bootstrap.
  # Treat it as a candidate, not as the Swift.org release binary.
  swift-624 = let swift = pkgs.swiftPackages.buildSwiftPackages.buildSwiftPackages.swift;
    in assert pkgs.lib.getVersion swift == "6.2.4"; swift;
} else {})
