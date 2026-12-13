# Routine scenarios declare only the combinations we actually intend to measure.
# Adding a registry entry never implicitly multiplies unrelated experiments.
# Omitted test families select nothing; only declare nonempty selections.
let
  basic = [ "minimal" "handmade" ];
  handmadeOptimisations = builtins.attrNames (import ../minimal-build-profiles.nix).handmadeOptimisations;
  both = [ "device" "simulator" ];
  sim = [ "simulator" ];
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
  zigCompilers = map (version: "zig" + version + "-cc") (builtins.attrNames sources.zigReleases);
  sdks = import ../sdks.nix;
  sdkNames = predicate: builtins.filter (name: predicate sdks.${name}) (builtins.attrNames sdks);
  native = apps: targets: linkers: {
    inherit apps targets linkers; sdks = [ "apple" ]; compilers = [ "apple-clang" ];
  };
  linux = sdks: targets: linkers: {
    inherit sdks targets linkers; apps = basic; compilers = [ "llvm22-clang" ];
  };
  pairedSuites = names: builtins.concatMap (name: [ name (name + "-scalino") ]) names;
  linkerRegistry = import ./linkers.nix;
  lldVariants = builtins.filter (name: linkerRegistry.${name}.kind == "lld") (builtins.attrNames linkerRegistry);
  suite = import ./lit-suite.nix;
  macho = linker: llvm: tests: { inherit linker llvm tests; project = "lld"; directory = "MachO"; };
  cross = names: map (linker: macho linker suite.commonVersion suite.tests) names;
  matching = tests: map (linker: macho linker linkerRegistry.${linker}.version tests);
  # Deliberate identical-file controls: some files do not exist in older releases.
  compilerFileControls = [ "21" "22" "23" ];
  codegenRegressions = llvm: [
      { inherit llvm; project = "llvm"; directory = "CodeGen/AArch64"; tests = [
        "addrsig-macho.ll" "arm64-code-model-large-darwin.ll" "arm64-darwin-cc.ll"
        "arm64-tls-darwin.ll" "darwinpcs-tail.ll"
      ]; }
      { inherit llvm; project = "llvm"; directory = "CodeGen/X86"; tests = [ "asm-modifier-macho.ll" ]; }
    ];
  clangRegressions = llvm: [
      { inherit llvm; project = "clang"; directory = "CodeGen"; tests = [
        "darwin-sdk-version.c" "darwin-target-variant.c"
      ]; }
      { inherit llvm; project = "clang"; directory = "CodeGenObjC"; tests = [
        "optimized-setter-ios-device.m"
      ]; }
      { inherit llvm; project = "clang"; directory = "Driver"; tests = [
        "apple-os-triples.c" "darwin-invalid-os-versions.c"
      ]; }
    ];
  applications = {
  smoke = [
    (native basic both [ "apple-modern" ])
    (linux [ "minidarwin-21" ] both [ "mold" ])
  ];
  full = [
    (native basic both [ "apple-classic" ])
    (linux [ "minidarwin-21" ] both [ "llvm22" "cctools" "llvm22-upstream" "llvm22-pristine" "mold-upstream" ])
    (linux [ "isim" "ravynos" ] sim [ "mold" "llvm22" "cctools" ])
    (linux [ "scalino" "puredarwin" "zig-darwin-017" "tinygo-macos" ] both [ "llvm22" "cctools" ])
    (linux [ "scalino-ios" ] (both ++ [ "simulator-arm64" ]) [ "llvm22" "llvm22-upstream" "cctools" ])
    ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // { apps = [ "bazel-minimal" "handmade-uikit" ]; })
  ];
  experimental = [
    ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // { apps = [ "isim-pods" "isim-pods-debug" ]; })
    (linux [ "minidarwin-21" ] both lldVariants)
    ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // {
      apps = [ "raw-resource" "localized-fr" "localized-it" "settings-root" "settings-localized" ];
    })
    # Framework/header coverage probes; unsupported SDK contents are measured failures.
    ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
      apps = [ "bazel-minimal" "handmade-uikit" ];
    })
    ((linux [ "scalino-ios" ] (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ]) // {
      apps = [ "bazel-minimal" "handmade-uikit" ];
    })
    # Hold the SDK and linker constant to isolate compiler differences.
    ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
      compilers = map (v: "llvm" + v + "-clang") versions;
    })
  ];
  };
in {
  # Compare the original fork, patched fork and merged upstream without porting patches.
  mold-comparison = {
    applications = [ (linux [ "minidarwin-21" "scalino-ios" ] both
      [ "mold" "mold-upstream" "mold-main-upstream" ]) ];
  };
  # Native section alignment ablation; only Intel simulator uses the patched behaviour.
  mold-stub-alignment = {
    applications = [ (linux [ "minidarwin-21" "scalino-ios" ] sim [
      "mold" "mold-no-stub-alignment" "mold-native-stub-alignment"
      "mold-main-upstream" "mold-main-native-stub-alignment"
    ]) ];
  };
  # One common cross-implementation control, including negative SDK fixtures.
  sdk-comparison = {
    applications = [
      (linux (sdkNames (d: d.host == "linux")) (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ])
    ];
  };
  public-framework-headers = {
    applications = [ ((linux [ "apple-oss-blocks" "apple-oss-commoncrypto" "apple-oss-cctools-headers" "apple-oss-dyld-headers" "apple-oss-corefoundation" "swift-corefoundation" "apple-oss-iokituser" ]
      (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ]) // {
      apps = [ "handmade" "handmade-uikit" "bazel-minimal" ];
    }) ];
  };
  upstream-framework-overlays = {
    applications = [ ((linux [ "graphics-gd-ios" "graphics-gd-macos" "xenolith-open-overlay" "anyfs-frameworks" ]
      (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ]) // {
      apps = [ "handmade" "handmade-uikit" "bazel-minimal" ];
    }) ];
  };
  open-objc-headers = {
    applications = [ ((linux [ "omarchy-headers" "apple-oss-objc4" ] [ "device" ] [ "llvm22-upstream" ]) // {
      apps = [ "handmade" "handmade-uikit" "bazel-minimal" ];
    }) ];
  };
  padmint-sdk = {
    applications = [ (linux [ "padmint" ] [ "device" ] [ "llvm22-upstream" ]) ];
  };
  partial-sdk-controls = {
    applications = [ (linux (sdkNames (d: (d.assembly.kind or null) == "source-layout" && !(d.assembly ? nixpkgs)))
      (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ]) ];
  };
  alternative-linkers = {
    applications = [ (linux [ "minidarwin-21" ] both [ "qld" "sold" "forged" "cctools-current" "bald" "wild" "mold-cpp-historical" ]) ];
    regressions = [{ linker = "cctools-current"; compiler = "llvm22-clang"; }];
  };
  xold-dynamic-control = {
    applications = [ (linux [ "minidarwin-21" ] both [ "xold" ]) ];
  };
  alternative-compilers = {
    applications = [ ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
      apps = [ "handmade" ]; compilers = [ "tinycc" ];
    }) ];
  };
  cproc-compilers = {
    applications = [ ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
      apps = [ "minimal-c" ]; compilers = [ "cproc-qbe12" "cproc-qbe13" "cproc-qbego" ];
    }) ];
  };
  zig-native-linker = {
    applications = [ (linux [ "minidarwin-21" ] [ "device" ] [ "zig-native" ]) ];
  };
  standalone-zig-linkers = {
    applications = [ (linux [ "minidarwin-21" ] both [ "zld-rexicon" "zld-luuk" "zelda" "zld-moosichu" ]) ];
  };
  alternative-assemblers = {
    applications = [
      ((linux [ "minidarwin-21" ] sim [ "llvm22-upstream" ]) // {
        apps = [ "minimal" ]; compilers = [ "nasm" "yasm" ];
      })
      ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
        apps = [ "minimal" ]; compilers = [ "rsasm" ];
      })
    ];
  };
  # Isolate SDK versions from compiler versions; no full Cartesian product.
  open-darwin-sdks = {
    applications = [
      (linux [ "osxcross-open-265-core" "osxcross-open-265-full" ] both [ "llvm22-upstream" "cctools" ])
      (linux [ "bitten-darwin" ] sim [ "llvm22-upstream" "cctools" ])
    ];
  };
  darling-control = {
    applications = [ (linux [ "darling" ] sim [ "llvm22-upstream" "cctools" ]) ];
  };
  minidarwin-releases = {
    applications = map
      (sdk: linux [ sdk ] sdks.${sdk}.targets [ "llvm22-upstream" "cctools" ])
      (sdkNames (d: (d.repo or null) == sources.sdkReleases.minidarwin.repo));
  };
  osxcross-releases = {
    applications = map
      (sdk: linux [ sdk ] sdks.${sdk}.targets [ "llvm22-upstream" ])
      (sdkNames (d: (d.repo or null) == sources.sdkReleases.osxcross-open.repo));
  };
  zig-sdks = {
    applications = [ (linux (sdkNames (d: (d.assembly.kind or null) == "source-layout" && d.assembly ? nixpkgs)) both [ "llvm22-upstream" "cctools" ]) ];
  };
  zig-compilers = {
    applications = [
      ((linux [ "minidarwin-21" "scalino-ios" ] both [ "llvm22-upstream" ]) // {
        apps = [ "handmade" "zig-c" ]; compilers = zigCompilers;
      })
      # Keep the independent Clang control for the original Zig C fixture.
      ((linux [ "minidarwin-21" "scalino-ios" ] both [ "llvm22-upstream" ]) // {
        apps = [ "zig-c" ];
      })
    ];
  };
  zig-embed = {
    applications = [ ((linux [ "minidarwin-21" "scalino-ios" ] both [ "llvm22-upstream" ]) // {
      apps = [ "zig-c-embed" ]; compilers = [ "llvm22-clang" "llvm23-clang" "zig16-cc" "zig17-cc" ];
    }) ];
  };
  llvm-lto = {
    compilerSuites = pairedSuites [ "llvm-lto-off" "llvm-lto-thin" "llvm-lto-full" ];
  };
  # Original synthetic LLVM stub: a negative control, not SDK qualification.
  llvm-sdk-fixture = {
    applications = [ (linux [ "llvm22-simulator-fixture" ] [ "simulator" "simulator-arm64" ] [ "llvm22-upstream" "llvm22" ]) ];
  };
  # No local Xcode project generation or alternate Swift build route.
  isim-samples = {
    applications = [ ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // {
      apps = [ "isim-asset-symbols" "isim-storyboards" "isim-core-data" "isim-core-ml" "isim-custom-intents" ];
    }) ];
  };
  optimisation = {
    applications = [ ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
      apps = handmadeOptimisations;
    }) ];
  };
  zig-optimisation = {
    applications = [ ((linux [ "scalino-ios" ] (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ]) // {
      apps = handmadeOptimisations;
      compilers = [ "zig16-cc" "zig17-cc" ];
    }) ];
  };
  llvm-more-unit-tests = {
    compilerSuites = pairedSuites [ "llvm-threads" "llvm-optimizer" "llvm-multisource-unit" ];
  };
  optimisation-scalino = {
    applications = [ ((linux [ "scalino-ios" ] (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ]) // {
      apps = handmadeOptimisations;
    }) ];
  };
  # Use upstream's maintained compile-time application collection unchanged.
  llvm-ctmark = {
    compilerSuites = pairedSuites [ "llvm-ctmark" ];
  };
  llvm-benchmarks = {
    compilerSuites = pairedSuites [ "llvm-benchmarks-c" "llvm-benchmarks-cxx" ];
  };
  # Larger original applications use the same upstream CMake and lit route.
  llvm-applications = {
    compilerSuites = pairedSuites [ "llvm-applications-c" "llvm-applications-cxx" ];
  };
  # Full native directory discovery, not another maintained test inventory.
  macho-discovery = {
    regressions = matching null lldVariants;
  };
  llvm-mc-versions = {
    regressions = map (llvm: { inherit llvm; project = "llvm"; directory = "MC/MachO"; tests = null; }) suite.versions;
  };
  llvm-macho-inspection = {
    regressions = builtins.concatMap (llvm: map (directory: {
      inherit llvm directory; project = "llvm"; tests = null;
    }) [ "tools/llvm-objdump/MachO" "tools/llvm-readobj/MachO" "tools/llvm-lipo" ]) suite.versions;
  };
  llvm-codegen-versions = {
    regressions = builtins.concatMap codegenRegressions compilerFileControls;
  };
  clang-regression-versions = {
    regressions = builtins.concatMap clangRegressions compilerFileControls;
  };
  macho-cross-discovery = {
    regressions = map (linker: macho linker suite.commonVersion null)
      lldVariants;
  };
  llvm-architecture = {
    compilerSuites = pairedSuites [ "llvm-architecture" ];
  };
  llvm-more-applications = {
    compilerSuites = pairedSuites [ "llvm-more-applications-c" "llvm-more-applications-cxx" ];
  };
  smoke = { applications = applications.smoke; };
  full = { applications = applications.full; regressions = cross [ "llvm22" ] ++ matching suite.tests [ "llvm22" "llvm22-upstream" ]; };
  experimental = {
    applications = applications.experimental;
    regressions = cross lldVariants
      ++ matching suite.tests lldVariants ++ [{ linker = "cctools"; compiler = "llvm22-clang"; }];
    # Explicit routine scope: registering a new research suite never enables it.
    compilerSuites = [
      "llvm-c" "llvm-cxx" "llvm-cxx-scalino"
      "llvm-float" "llvm-float-scalino" "llvm-float-llvm21" "llvm-float-llvm23"
      "llvm-float-simulator"
    ];
  };
}
