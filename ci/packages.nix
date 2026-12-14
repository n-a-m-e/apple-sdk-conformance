# One native package set for flake outputs, workers and dependency matrices.
{ system ? builtins.currentSystem
, inputs
, registry ? import ./registry.nix {}
, pkgs ? inputs.nixpkgs.legacyPackages.${system}
}:
let
  inherit (pkgs.lib) concatMapAttrs filterAttrs genAttrs' nameValuePair;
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
  linux = pkgs.stdenv.hostPlatform.isLinux;
  host = if linux then "linux" else if pkgs.stdenv.hostPlatform.isDarwin then "macos"
    else throw ("unsupported execution system " + system);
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
  sourcePackages = genAttrs' (builtins.attrNames (filterAttrs (_: input: !(input.flake or true)) sources.flakeInputs)) (key:
    nameValuePair ("source-" + key)
      ((pkgs.linkFarm ("conformance-source-" + key) {
        source = inputs.${key}.outPath;
      }).overrideAttrs (_: { preferLocalBuild = false; allowSubstitutes = true; }))
  );
  # Reuse native Cargo and CMake builders for source-only linker inputs.
  cmakeLinker = name: version: pkgs.stdenv.mkDerivation {
    pname = name; inherit version;
    src = inputs.${name}.outPath;
    nativeBuildInputs = with pkgs; [ cmake ninja pkg-config ];
    buildInputs = with pkgs; [ openssl zlib zstd tbb mimalloc ];
    cmakeFlags = [
      "-DMOLD_USE_SYSTEM_TBB=ON" "-DMOLD_USE_SYSTEM_MIMALLOC=ON"
    ];
  };
  cargoTool = name: version: attrs: pkgs.rustPlatform.buildRustPackage ({
    pname = name; inherit version;
    src = inputs.${name}.outPath;
    cargoLock.lockFile = inputs.${name}.outPath + "/Cargo.lock";
  } // attrs);
  # Each selected upstream workspace package declares its own executable.
  cargoBinary = name: version: crate: features: attrs:
    cargoTool name version ({
      cargoBuildFlags = [ "-p" crate ];
      buildNoDefaultFeatures = true;
      buildFeatures = features;
      doCheck = false;
    } // attrs);
  revision = name: builtins.substring 0 12 inputs.${name}.rev;
  moldFeatures = [ "macho-arm64" "macho-x86_64" ];
  moldInputs = { nativeBuildInputs = [ pkgs.pkg-config pkgs.cmake ]; };
  # Old standalone Zig linkers use their native build system with the original
  # package cache entries from each upstream build.zig.zon. No network in builds.
  zigLinker = name: version: dependencies:
    let
      zig = sources.packageFrom pkgs inputs sources.zigReleases.${version};
      cache = pkgs.linkFarm (name + "-dependencies") (builtins.mapAttrs (_: key: inputs.${key}.outPath) dependencies);
    in pkgs.stdenv.mkDerivation {
      pname = name; version = revision name;
      src = inputs.${name}.outPath;
      # Native Zig hooks own cache initialization, build/install phases
      # and baseline CPU flags.
      nativeBuildInputs = [ zig.hook ];
      preBuild = ''
        mkdir -p "$ZIG_GLOBAL_CACHE_DIR/p"
        # Keep pinned package trees immutable; Zig opens cache hits as sources.
        cp -RP ${cache}/. "$ZIG_GLOBAL_CACHE_DIR/p/"
      '';
    };
  cprocFrontend = key: pkgs.stdenv.mkDerivation {
    pname = key; version = revision key;
    src = inputs.${key}.outPath;
  };
  qbe13 = pkgs.qbe.overrideAttrs (finalAttrs: _: {
    version = "1.3";
    src = pkgs.fetchurl {
      url = "https://c9x.me/compile/release/qbe-${finalAttrs.version}.tar.xz";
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
    mold = cargoBinary "mold" (revision "mold") "mold-macho-cli" moldFeatures moldInputs;
    # The upstream installer supplies the argv[0]-selected Mach-O alias.
    mold-main = cargoBinary "mold-main" (revision "mold-main") "mold" moldFeatures (moldInputs // {
      installPhase = ''
        runHook preInstall
        PREFIX="$out" CARGO_TARGET_DIR="$PWD/target/${pkgs.stdenv.targetPlatform.rust.cargoShortTarget}" sh ./install-mold.sh
        runHook postInstall
      '';
    });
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
    rsasm = pkgs.rustPlatform.buildRustPackage (finalAttrs: {
      pname = "rsasm"; version = "0.1.3";
      src = pkgs.fetchCrate {
        inherit (finalAttrs) pname version;
        unpack = false;
        sha256 = "120f78fcb5febcab9e5a2ce43f3df7e4e6040f026d37d7fa6c9b27a68684726f";
      };
      cargoLock.lockFileContents = ''
        version = 4

        [[package]]
        name = "${finalAttrs.pname}"
        version = "${finalAttrs.version}"
      '';
      buildNoDefaultFeatures = true;
      buildFeatures = [ "x86" "aarch64" ];
    });
    zld-rexicon = zigLinker "zld-rexicon" "13" { "1220841471bd4891cbb199d27cc5e7e0fb0a5b7c5388a70bd24fa3eb7285755c396c" = "zig-yaml-rexicon"; "12207252f0592e53e8794d5a41409791d5c8c70e0de67bfba48844406619847cc971" = "zig-dis-rexicon"; };
    zld-luuk = zigLinker "zld-luuk" "11" { "1220f0c7649b960b95377376700ffdc5ac7dd6607c1594f77d15e2a8bdaa01d1a7d9" = "zig-yaml-luuk"; "12207518098c2965ba734d04b086d724df4b4cb42ebe228f4cc143250a075d6265f8" = "zig-dis-legacy"; };
    zelda = zigLinker "zelda" "11" { "122055ce75eb5bf7dafab5dcb007f945672e10bf89156f2eec4ae0de6e682adb2596" = "zig-yaml-zelda"; "12207518098c2965ba734d04b086d724df4b4cb42ebe228f4cc143250a075d6265f8" = "zig-dis-legacy"; };
    zld-moosichu = zigLinker "zld-moosichu" "10" {  };
    cproc-qbe12 = cprocPipeline "cproc-qbe12" "cproc12" pkgs.qbe;
    cproc-qbe13 = cprocPipeline "cproc-qbe13" "cproc13" qbe13;
    cproc-qbego = cprocPipeline "cproc-qbego" "cproc13" qbeGo;
    xold = cargoTool "xold" "0.0.1" {};
    qld = cargoTool "qld" "0.1.1" {};
    wild = cargoBinary "wild" "0.11.0" "wild-linker" [ "macho" ] {};
  };
  toolPackages = builtins.mapAttrs (_: definition:
    let
      base = if definition ? package then sources.packageFrom pkgs inputs definition
        else let tool = customTools.${definition.sourceKey};
          in assert !(definition ? release) || tool.version == definition.release; tool;
      patches = import ./patches.nix { inherit pkgs definition; };
      keepPackaging = definition.packagingPatches or true;
    in assert !(definition ? packageAttrs);
      if patches == [] && keepPackaging then base else base.overrideAttrs (old: {
        patches = (if keepPackaging then old.patches or [] else []) ++ patches;
      }))
    (filterAttrs (_: d: builtins.elem host d.hosts && (d ? package || d ? sourceKey))
      (registry.compilers // registry.linkers));
  sdkPackages = concatMapAttrs (sdk: def: genAttrs' def.targets (target:
    nameValuePair ("sdk-" + sdk + "-" + target) (import ./sdk.nix {
      inherit sdk target pkgs inputs distributionPackages def;
    }))) (filterAttrs (_: d: builtins.elem host d.hosts && d ? assembly) registry.sdks);
  suite = import ./lit-suite.nix;
  llvmFor = version: name: sources.packageFrom pkgs inputs (sources.llvmPackage version name);
  llvmTools = genAttrs' (builtins.attrNames sources.llvmReleases) (version:
    nameValuePair ("lit-llvm-" + version) (llvmFor version "llvm"));
  # Reuse native package build inputs to generate the original upstream test sites.
  sitePackages = genAttrs' suite.versions (version:
    let llvm = llvmFor version "llvm"; in nameValuePair ("llvm-site-shell-" + version) (pkgs.mkShell {
      # Native LLVM installs its TableGen utility alongside the other tools.
      inputsFrom = map (llvmFor version) [ "llvm" "clang-unwrapped" "lld" ];
      packages = commonTools ++ [ pkgs.perl llvm.dev llvm ];
    }));

in
{
  worker-tools = environment "conformance-worker-tools" (commonTools ++ [ pkgs.cmake pkgs.ninja pkgs.gnumake pkgs.perl ]);
  verify-tools = environment "conformance-verify-tools" (with pkgs; [
    python3 diffutils gnutar
    # Inspect all candidates with the newest release in the immutable catalog,
    # not with the compiler selected for a particular application experiment.
    (llvmFor sources.newestLLVM "llvm")
    file
  ]);
} // sourcePackages // toolPackages // sdkPackages // llvmTools // (if linux then sitePackages // distributionPackages // {
  inherit (pkgs) nix-eval-jobs actionlint zizmor diffoscope;
  # Pinned Nixpkgs already builds Swift 6.2.4 as its stage-2 bootstrap.
  # Treat it as a candidate, not as the Swift.org release binary.
  swift-624 = let swift = pkgs.swiftPackages.buildSwiftPackages.buildSwiftPackages.swift;
    in assert pkgs.lib.getVersion swift == "6.2.4"; swift;
} else {})
