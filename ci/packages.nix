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
  cargoTool = name: version: attrs: pkgs.rustPlatform.buildRustPackage ({
    pname = name; inherit version;
    src = inputs.${name}.outPath;
    cargoLock.lockFile = inputs.${name}.outPath + "/Cargo.lock";
  } // attrs);
  # Both Rust Mold revisions use the common Cargo builder. The merged
  # executable requires its documented ld64 name to select Mach-O.
  moldCargo = name: crate: attrs: cargoTool name
    (builtins.substring 0 12 inputs.${name}.rev) ({
      nativeBuildInputs = [ pkgs.pkg-config pkgs.cmake ];
      cargoBuildFlags = [ "-p" crate "--bin" "mold" ];
      cargoInstallFlags = [ "-p" crate "--bin" "mold" ];
      buildNoDefaultFeatures = true;
      buildFeatures = [ "macho-arm64" "macho-x86_64" ];
      doCheck = false;
    } // attrs);
  # Old standalone Zig linkers use their native build system with the original
  # package cache entries from each upstream build.zig.zon. No network in builds.
  zigLinker = name: version: dependencies:
    let
      zig = sources.packageFrom pkgs inputs sources.zigReleases.${version};
      cache = pkgs.linkFarm (name + "-dependencies") (builtins.mapAttrs (_: key: inputs.${key}.outPath) dependencies);
    in pkgs.stdenvNoCC.mkDerivation {
      pname = name; version = "0.0.3";
      src = inputs.${name}.outPath;
      nativeBuildInputs = [ zig ];
      dontConfigure = true;
      buildPhase = ''
        runHook preBuild
        export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
        export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local-cache"
        mkdir -p "$ZIG_GLOBAL_CACHE_DIR/p"
        cp -aL ${cache}/. "$ZIG_GLOBAL_CACHE_DIR/p/"
        chmod -R u+w "$ZIG_GLOBAL_CACHE_DIR"
        zig build --prefix "$out"
        runHook postBuild
      '';
      installPhase = ''test -x "$out/bin/ld64.zld"'';
    };
  cprocFrontend = key: pkgs.stdenv.mkDerivation {
    pname = key; version = "unstable";
    src = inputs.${key}.outPath;
    dontConfigure = true;
    buildFlags = [ "cproc-qbe" ];
    installPhase = ''
      runHook preInstall
      install -Dm755 cproc-qbe "$out/bin/cproc-qbe"
      runHook postInstall
    '';
  };
  qbe13 = pkgs.qbe.overrideAttrs (_: {
    version = "1.3";
    src = pkgs.fetchurl {
      url = "https://c9x.me/compile/release/qbe-1.3.tar.xz";
      sha256 = "d587905d620dc5e1d2bfa7c2cc642b9b837aa89a3188c6e37b53d756cf66e320";
    };
    patches = [];
  });
  qbeGo = pkgs.buildGoModule {
    pname = "qbe-go"; version = "unstable";
    src = inputs.qbe-go.outPath; vendorHash = null;
    subPackages = [ "cmd/qbe-go" ];
    env.CGO_ENABLED = "0";
    doCheck = false;
  };
  cprocPipeline = name: frontend: backend: environment name [
    (cprocFrontend frontend) backend customTools.rsasm
  ];
  # Every selected package uses one override path.
  customTools = {
    mold = moldCargo "mold" "mold-macho-cli" {};
    mold-main = moldCargo "mold-main" "mold" {
      postInstall = ''mv "$out/bin/mold" "$out/bin/ld64.mold"'';
    };
    cctools = import ./cctools-packages.nix {
      inherit pkgs inputs; sourceKey = "cctools"; version = "956.6";
    };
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
    zld-rexicon = zigLinker "zld-rexicon" "13" { "1220841471bd4891cbb199d27cc5e7e0fb0a5b7c5388a70bd24fa3eb7285755c396c" = "zig-yaml-rexicon"; "12207252f0592e53e8794d5a41409791d5c8c70e0de67bfba48844406619847cc971" = "zig-dis-rexicon"; };
    zld-luuk = zigLinker "zld-luuk" "11" { "1220f0c7649b960b95377376700ffdc5ac7dd6607c1594f77d15e2a8bdaa01d1a7d9" = "zig-yaml-luuk"; "12207518098c2965ba734d04b086d724df4b4cb42ebe228f4cc143250a075d6265f8" = "zig-dis-legacy"; };
    zelda = zigLinker "zelda" "11" { "122055ce75eb5bf7dafab5dcb007f945672e10bf89156f2eec4ae0de6e682adb2596" = "zig-yaml-zelda"; "12207518098c2965ba734d04b086d724df4b4cb42ebe228f4cc143250a075d6265f8" = "zig-dis-legacy"; };
    zld-moosichu = zigLinker "zld-moosichu" "10" {  };
    cproc-qbe12 = cprocPipeline "cproc-qbe12" "cproc12" pkgs.qbe;
    cproc-qbe13 = cprocPipeline "cproc-qbe13" "cproc13" qbe13;
    cproc-qbego = cprocPipeline "cproc-qbego" "cproc13" qbeGo;
    xold = cargoTool "xold" "0.0.1" {};
    qld = cargoTool "qld" "0.1.1" {};
    wild = cargoTool "wild" "0.11.0" {
      cargoBuildFlags = [ "-p" "wild-linker" "--bin" "wild" ];
      cargoInstallFlags = [ "-p" "wild-linker" "--bin" "wild" ];
      buildNoDefaultFeatures = true;
      buildFeatures = [ "macho" ];
      doCheck = false;
    };
  };
  toolPackages = builtins.mapAttrs (_: definition:
    let base = if definition ? package then
      sources.packageFrom pkgs inputs definition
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
  llvmFor = version: (sources.packageSet pkgs inputs (sources.llvmNixpkgs version))."llvmPackages_${version}";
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
