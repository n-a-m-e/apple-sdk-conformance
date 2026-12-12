# One native package set for flake outputs, workers and dependency matrices.
{ system ? builtins.currentSystem
, inputs ? {}
, pkgs ? (inputs.nixpkgs or (builtins.getFlake (import ./sources.nix).nixpkgs)).legacyPackages.${system}
}:
let
  registry = import ./registry.nix {};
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
  compilerPackages = builtins.mapAttrs (id: _: import ./compiler-package.nix { inherit id system pkgs inputs; })
    (filterAttrs (_: d: d.kind == "nix") registry.compilers);
  linkerPackages = builtins.mapAttrs (id: _: import ./linker-package.nix { inherit id system pkgs inputs; })
    (filterAttrs (_: d: builtins.elem "linux" d.hosts && d.kind != "native") registry.linkers);
  sdkPackages = builtins.listToAttrs (builtins.concatMap (sdk:
    builtins.concatMap (target:
      let stages = import ./sdk.nix { inherit sdk target pkgs; };
      in map (stage: { name = "sdk-" + sdk + "-" + target + "-" + stage; value = stages.${stage}; })
        [ "original" "compiled" "linked" ]
    ) registry.sdks.${sdk}.targets
  ) (builtins.attrNames (filterAttrs (_: d: d.host == "linux") registry.sdks)));
  suite = import ./lit-suite.nix;
  llvmTools = builtins.listToAttrs (map (version: {
    name = "lit-llvm-" + version;
    value = pkgs."llvmPackages_${version}".llvm;
  }) (pkgs.lib.unique ([ suite.commonVersion ] ++ suite.matchingVersions)));
  # Native CMake toolchain files reference the very same dependency derivations
  # as ordinary workers. Only the configuration, not measured binaries, is cached.
  cmakeToolchains = pkgs.lib.mapAttrs' (name: s:
    let
      cc = compilerPackages.${s.compiler};
      ld = linkerPackages.${s.linker};
      sdk = sdkPackages."sdk-${s.sdk}-${s.target}-linked";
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
  inspection-llvm = pkgs.llvmPackages_21.llvm;
  worker-tools = environment "conformance-worker-tools" commonTools;
  verify-tools = environment "conformance-verify-tools" (commonTools ++ [ pkgs.llvmPackages_21.llvm ]);
} // (if linux then compilerPackages // linkerPackages // sdkPackages // llvmTools // cmakeToolchains // {
  # Standalone SDK probe: consume upstream Apple TAPI from Nixpkgs directly.
  # The cctools port retains its own linked libtapi dependency.
  tapi = pkgs.libtapi.bin;
  classic-test-tools = environment "conformance-classic-test-tools" (commonTools ++ [ pkgs.gnumake pkgs.perl ]);
  reduction-tools = environment "conformance-reduction-tools" (commonTools ++ [ pkgs.creduce ]);
  # Inherit the actual Nixpkgs LLD build dependencies for upstream CMake.
  # This is a configuration-only development shell, not a second linker build.
  lld-site-shell = pkgs.mkShell {
    inputsFrom = [ pkgs.llvmPackages_22.lld ];
    packages = commonTools ++ [ pkgs.python3 pkgs.cmake pkgs.ninja ];
  };
  lld-site-llvm-dev = pkgs.llvmPackages_22.llvm.dev;
  lld-site-tblgen = pkgs.llvmPackages_22.tblgen;
  compiler-suite-tools = environment "conformance-compiler-suite-tools" (commonTools ++ [ pkgs.cmake pkgs.ninja ]);
  reprotest-tools = environment "conformance-reprotest-tools" (commonTools ++ [ pkgs.diffoscopeMinimal ]);
} else {})
