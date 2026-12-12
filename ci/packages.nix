# One native package set for flake outputs, workers and dependency matrices.
{ system ? builtins.currentSystem
, inputs ? {}
, registry ? import ./registry.nix {}
, pkgs ? (inputs.nixpkgs or (builtins.getFlake (import ./sources.nix).nixpkgs)).legacyPackages.${system}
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
  isimSource = (builtins.fromJSON (builtins.readFile ./official-sources.json)).isim;
  isimRelease = sources.sdkReleases.isim;
  isimAsset = isimRelease.assets.simulator;
  sourcePackages = builtins.listToAttrs (map (key: {
    name = "source-" + key;
    value = (pkgs.linkFarm ("conformance-source-" + key) {
      source = (if key == "isim-project" then builtins.fetchTree (builtins.removeAttrs isimSource [ "lastModified" ])
        else inputs.${key} or (builtins.fetchTree (sources.uri key))).outPath;
    }).overrideAttrs (_: { preferLocalBuild = false; allowSubstitutes = true; });
  }) [ "handmade" "bazel" "uikit" "lit" "lit22" "lit23" "ld64" "llvm-test-suite" "isim-project" ]);
  compilerPackages = builtins.mapAttrs (id: definition: import ./compiler-package.nix { inherit id definition system pkgs inputs; })
    (filterAttrs (_: d: d.kind == "nix") registry.compilers);
  linkerPackages = builtins.mapAttrs (id: definition: import ./linker-package.nix { inherit id definition system pkgs inputs; })
    (filterAttrs (_: d: builtins.elem "linux" d.hosts && d.kind != "native") registry.linkers);
  sdkPackages = builtins.listToAttrs (builtins.concatMap (sdk:
    builtins.concatMap (target:
      [{ name = "sdk-" + sdk + "-" + target; value = import ./sdk.nix { inherit sdk target pkgs; def = registry.sdks.${sdk}; }; }]
    ) registry.sdks.${sdk}.targets
  ) (builtins.attrNames (filterAttrs (_: d: d.host == "linux") registry.sdks)));
  suite = import ./lit-suite.nix;
  llvmTools = builtins.listToAttrs (map (version: {
    name = "lit-llvm-" + version;
    value = pkgs."llvmPackages_${version}".llvm;
  }) (pkgs.lib.unique ([ suite.commonVersion ] ++ suite.matchingVersions)));
  # Version-matched LLVM development outputs configure upstream's own test site.
  lldSitePackages = builtins.listToAttrs (builtins.concatMap (version:
    let llvm = pkgs."llvmPackages_${version}"; in [
      { name = "lld-site-shell-" + version; value = pkgs.mkShell {
          inputsFrom = [ llvm.lld ];
          packages = commonTools ++ [ pkgs.cmake pkgs.ninja llvm.llvm.dev llvm.tblgen ];
        }; }
      { name = "lld-site-llvm-dev-" + version; value = llvm.llvm.dev; }
      { name = "lld-site-tblgen-" + version; value = llvm.tblgen; }
    ]) (pkgs.lib.unique ([ suite.commonVersion ] ++ suite.matchingVersions)));
  # Native CMake toolchain files reference the very same dependency derivations
  # as ordinary workers. Only the configuration, not measured binaries, is cached.
  cmakeToolchains = pkgs.lib.mapAttrs' (name: s:
    let
      cc = compilerPackages.${s.compiler};
      ld = linkerPackages.${s.linker};
      sdk = sdkPackages."sdk-${s.sdk}-${s.target}";
      llvm = llvmTools."lit-llvm-${s.inspectVersion}";
    in pkgs.lib.nameValuePair ("cmake-toolchain-" + name) (pkgs.writeTextFile {
      name = "conformance-" + name + "-toolchain.cmake";
      allowSubstitutes = true;
      preferLocalBuild = false;
      text = ''
        set(CMAKE_SYSTEM_NAME Generic)
        set(CMAKE_SYSTEM_PROCESSOR "${s.processor}")
        set(CMAKE_C_COMPILER "${cc}/bin/clang")
        set(CMAKE_CXX_COMPILER "${cc}/bin/clang++")
        set(CMAKE_C_COMPILER_TARGET "${s.triple}")
        set(CMAKE_CXX_COMPILER_TARGET "${s.triple}")
        set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
        set(CMAKE_AR "${llvm}/bin/llvm-ar")
        set(CMAKE_RANLIB "${llvm}/bin/llvm-ranlib")
        set(CMAKE_STRIP "${llvm}/bin/llvm-strip")
        set(CMAKE_C_FLAGS_INIT "-isysroot ${sdk}")
        set(CMAKE_CXX_FLAGS_INIT "-isysroot ${sdk}")
        set(CMAKE_EXE_LINKER_FLAGS_INIT "-fuse-ld=${ld}/bin/ld64.lld -nostdlib -Wl,-lSystem,-no_adhoc_codesign")
        set(CMAKE_FIND_ROOT_PATH "${sdk}")
        set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
        set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
        set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
        set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
      '';
    })
  ) (import ./compiler-suites.nix);
in
{
  worker-tools = environment "conformance-worker-tools" commonTools;
  verify-tools = environment "conformance-verify-tools" (commonTools ++ [ pkgs.llvmPackages_21.llvm ]);
  compiler-suite-tools = environment "conformance-compiler-suite-tools" (commonTools ++ [ pkgs.cmake pkgs.ninja ]);
} // sourcePackages // llvmTools // (if linux then compilerPackages // linkerPackages // sdkPackages // cmakeToolchains // lldSitePackages // {
  inherit (pkgs) nix-eval-jobs actionlint zizmor;
  # Pinned Nixpkgs already builds Swift 6.2.4 as its stage-2 bootstrap.
  # Treat it as a candidate, not as the Swift.org release binary.
  isim-swift = let swift = pkgs.swiftPackages.buildSwiftPackages.buildSwiftPackages.swift;
    in assert pkgs.lib.getVersion swift == "6.2.4"; swift;
  # The pinned upstream release contains its own builder and SDK; no local builder.
  isim-distribution = import ./sdk-assembly.nix {
    inherit pkgs;
    name = "isim-distribution";
    assembly = { kind = "archive"; root = "isim-0.36.0-linux-x86_64"; };
    source = pkgs.fetchurl {
      url = "https://github.com/${isimRelease.repo}/releases/download/${isimRelease.tag}/${isimAsset.name}";
      inherit (isimAsset) sha256;
    };
  };
  classic-test-tools = environment "conformance-classic-test-tools" (commonTools ++ [ pkgs.gnumake pkgs.perl ]);
} else { official-tools = environment "conformance-official-tools" (commonTools ++ (with pkgs; [ git zip unzip file libarchive xcodegen ])); })
