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
  # Reuse native Cargo and CMake builders for source-only linker inputs.
  cmakeLinker = name: version: pkgs.stdenv.mkDerivation {
    pname = name; inherit version;
    src = inputs.${name}.outPath;
    nativeBuildInputs = with pkgs; [ cmake ninja pkg-config ];
    buildInputs = with pkgs; [ openssl zlib zstd tbb mimalloc ];
    cmakeFlags = [
      "-DMOLD_LTO=OFF" "-DMOLD_USE_SYSTEM_TBB=ON"
      "-DMOLD_USE_SYSTEM_MIMALLOC=ON" "-DBUILD_TESTING=OFF"
      "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
    ];
  };
  cargoLinker = name: version: attrs: pkgs.rustPlatform.buildRustPackage ({
    pname = name; inherit version;
    src = inputs.${name}.outPath;
    cargoLock.lockFile = inputs.${name}.outPath + "/Cargo.lock";
    postInstall = ''ln -s ${name} "$out/bin/ld64.${name}"'';
  } // attrs);
  # Every selected package uses one override path.
  customTools = {
    mold = import ./mold-package.nix { inherit pkgs; source = inputs.mold; };
    mold-main = import ./mold-package.nix { inherit pkgs; source = inputs.mold-main; };
    cctools = import ./cctools-packages.nix { inherit pkgs inputs; };
    cctools-current = import ./cctools-packages.nix {
      inherit pkgs inputs; sourceKey = "cctools-current"; version = "957.1";
    };
    sold = cmakeLinker "sold" "1.11.0";
    forged = cmakeLinker "forged" "1.11.0";
    mold-cpp-historical = cmakeLinker "mold-cpp-historical" "1.7.1";
    bald = inputs.bald.packages.${system}.bald-unwrapped;
    # Registry checksum of the dependency-free published crate, rather than an
    # unlocked development revision. Cargo resolves no external dependencies.
    rsasm = pkgs.rustPlatform.buildRustPackage {
      pname = "rsasm"; version = "0.1.3";
      src = pkgs.fetchurl {
        url = "https://static.crates.io/crates/rsasm/rsasm-0.1.3.crate";
        name = "rsasm-0.1.3.tar.gz";
        sha256 = "120f78fcb5febcab9e5a2ce43f3df7e4e6040f026d37d7fa6c9b27a68684726f";
      };
      cargoLock.lockFileContents = ''
        version = 4

        [[package]]
        name = "rsasm"
        version = "0.1.3"
      '';
      buildNoDefaultFeatures = true;
      buildFeatures = [ "x86" "aarch64" ];
    };
    qld = cargoLinker "qld" "0.1.1" {};
    wild = cargoLinker "wild" "0.11.0" {
      cargoBuildFlags = [ "-p" "wild-linker" "--bin" "wild" ];
      cargoInstallFlags = [ "-p" "wild-linker" "--bin" "wild" ];
      buildNoDefaultFeatures = true;
      buildFeatures = [ "macho" ];
      doCheck = false;
    };
  };
  toolPackages = builtins.mapAttrs (_: definition:
    let base = if definition ? package then
      pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." definition.package)
        (packageSet definition.nixpkgs)
      else customTools.${definition.sourceKey};
    in assert !(definition ? release) || base.version == definition.release;
    import ./package-overrides.nix { inherit pkgs definition base; })
    (filterAttrs (_: d: builtins.elem "linux" d.hosts)
      (registry.compilers // registry.linkers));
  sdkPackages = builtins.listToAttrs (builtins.concatMap (sdk:
    map (target:
      { name = "sdk-" + sdk + "-" + target; value = import ./sdk.nix { inherit sdk target pkgs inputs distributionPackages; def = registry.sdks.${sdk}; }; }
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
            ++ pkgs.lib.optional (project != "llvm") llvm.llvm;
          packages = commonTools ++ [ pkgs.cmake pkgs.ninja llvm.llvm.dev tblgen ]
            ++ pkgs.lib.optional (project == "clang") pkgs.perl;
        };
      };
    in [{ name = "llvm-tblgen-" + version; value = tblgen; }]
      ++ map shell [ "lld" "llvm" "clang" ]
  ) suite.versions);

in
{
  worker-tools = environment "conformance-worker-tools" (commonTools ++ [ pkgs.cmake pkgs.ninja pkgs.gnumake pkgs.perl ]);
  verify-tools = environment "conformance-verify-tools" (with pkgs; [ python3 diffutils llvmPackages_21.llvm file ]);
} // sourcePackages // (if linux then llvmTools // toolPackages // sdkPackages // sitePackages // distributionPackages // {
  inherit (pkgs) nix-eval-jobs actionlint zizmor diffoscope;
  # Pinned Nixpkgs already builds Swift 6.2.4 as its stage-2 bootstrap.
  # Treat it as a candidate, not as the Swift.org release binary.
  swift-624 = let swift = pkgs.swiftPackages.buildSwiftPackages.buildSwiftPackages.swift;
    in assert pkgs.lib.getVersion swift == "6.2.4"; swift;
} else {})
