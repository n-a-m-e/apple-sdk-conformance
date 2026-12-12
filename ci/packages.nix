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
  isimRelease = sources.sdkReleases.isim;
  isimAsset = isimRelease.assets.simulator;
  isimDistribution = import ./sdk-assembly.nix {
    inherit pkgs;
    name = "isim-distribution";
    assembly = { kind = "archive"; root = "isim-0.36.0-linux-x86_64"; };
    source = pkgs.fetchurl {
      url = "https://github.com/${isimRelease.repo}/releases/download/${isimRelease.tag}/${isimAsset.name}";
      inherit (isimAsset) sha256;
    };
  };
  sourcePackages = builtins.listToAttrs (map (key: {
    name = "source-" + key;
    value = (pkgs.linkFarm ("conformance-source-" + key) {
      source = inputs.${key}.outPath;
    }).overrideAttrs (_: { preferLocalBuild = false; allowSubstitutes = true; });
  }) (pkgs.lib.unique (
    [ suite.sourceKey (builtins.fromJSON (builtins.readFile ../tests/ld64-regressions.json)).source ]
    ++ map (s: s.sourceKey) (builtins.attrValues suite.matching)
    ++ builtins.concatMap (s: [ s.sourceKey s.litSourceKey ]) (builtins.attrValues (import ./compiler-suites.nix))
    ++ map (a: a.sourceKey) (builtins.filter (a: a ? sourceKey) (builtins.attrValues registry.apps))
  )));
  # Select native packages directly; retain only actual custom build recipes.
  packageSet = uri: if uri == sources.nixpkgs then pkgs
    else if uri == sources.llvmNixpkgs "17" then inputs.nixpkgs17.legacyPackages.${system}
    else throw "Compiler package sets must be declared in the root flake";
  compilerPackages = builtins.mapAttrs (_: definition:
    let selected = packageSet definition.nixpkgs;
        base = pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package) selected;
    in import ./package-overrides.nix { pkgs = selected; inherit definition base; })
    (filterAttrs (_: d: d.kind == "nix") registry.compilers);
  mold = import ./mold-package.nix {
    inherit pkgs;
    source = inputs.mold;
  };
  classic = (import ./cctools-packages.nix { inherit pkgs inputs; }).classic;
  linkerPackages = builtins.mapAttrs (_: definition:
    let
      version = definition.version;
      selected = packageSet (sources.llvmNixpkgs version);
      lld = selected."llvmPackages_${version}".lld;
      base = if definition.kind == "lld" then
        assert lld.version == sources.llvmReleases.${version}; lld
        else if definition.kind == "mold" then mold
        else if definition.kind == "cctools" then classic
        else throw "Native Apple toolchains are installed, never patched here";
    in import ./package-overrides.nix { inherit pkgs definition base; })
    (filterAttrs (_: d: builtins.elem "linux" d.hosts && d.kind != "native") registry.linkers);
  sdkPackages = builtins.listToAttrs (builtins.concatMap (sdk:
    builtins.concatMap (target:
      [{ name = "sdk-" + sdk + "-" + target; value = import ./sdk.nix { inherit sdk target pkgs inputs isimDistribution; def = registry.sdks.${sdk}; }; }]
    ) registry.sdks.${sdk}.targets
  ) (builtins.attrNames (filterAttrs (_: d: d.host == "linux") registry.sdks)));
  suite = import ./lit-suite.nix;
  llvmFor = version: (packageSet (sources.llvmNixpkgs version))."llvmPackages_${version}";
  llvmTools = builtins.listToAttrs (map (version: {
    name = "lit-llvm-" + version;
    value = (llvmFor version).llvm;
  }) (pkgs.lib.unique ([ suite.commonVersion ] ++ suite.matchingVersions)));
  # Version-matched LLVM development outputs configure upstream's own test site.
  lldSitePackages = builtins.listToAttrs (builtins.concatMap (version:
    let llvm = llvmFor version; tblgen = llvm.tblgen or llvm.llvm; in [
      { name = "lld-site-shell-" + version; value = pkgs.mkShell {
          inputsFrom = [ llvm.lld ];
          packages = commonTools ++ [ pkgs.cmake pkgs.ninja llvm.llvm.dev tblgen ];
        }; }
      { name = "lld-site-llvm-dev-" + version; value = llvm.llvm.dev; }
      { name = "lld-site-tblgen-" + version; value = tblgen; }
    ]) (pkgs.lib.unique ([ suite.commonVersion ] ++ suite.matchingVersions)));

in
{
  worker-tools = environment "conformance-worker-tools" commonTools;
  verify-tools = environment "conformance-verify-tools" (commonTools ++ [ pkgs.llvmPackages_21.llvm pkgs.file ]);
  compiler-suite-tools = environment "conformance-compiler-suite-tools" (commonTools ++ [ pkgs.cmake pkgs.ninja ]);
} // sourcePackages // llvmTools // (if linux then compilerPackages // linkerPackages // sdkPackages // lldSitePackages // {
  inherit (pkgs) nix-eval-jobs actionlint zizmor diffoscope;
  # Configure upstream LLVM's own test site, using native package build inputs.
  # The worker executes the already packaged tools, not a new LLVM build.
  llvm-site-shell-22 = pkgs.mkShell {
    inputsFrom = [ (llvmFor "22").llvm ];
    packages = commonTools ++ [ pkgs.cmake pkgs.ninja ];
  };
  clang-site-shell-22 = pkgs.mkShell {
    inputsFrom = [ (llvmFor "22").llvm (llvmFor "22").clang-unwrapped ];
    packages = commonTools ++ [ pkgs.cmake pkgs.ninja pkgs.perl ];
  };
  # Pinned Nixpkgs already builds Swift 6.2.4 as its stage-2 bootstrap.
  # Treat it as a candidate, not as the Swift.org release binary.
  isim-swift = let swift = pkgs.swiftPackages.buildSwiftPackages.buildSwiftPackages.swift;
    in assert pkgs.lib.getVersion swift == "6.2.4"; swift;
  # The pinned upstream release contains its own builder and SDK; no local builder.
  isim-distribution = isimDistribution;
  classic-test-tools = environment "conformance-classic-test-tools" (commonTools ++ [ pkgs.gnumake pkgs.perl ]);
} else {})
