# Routine scenarios declare only the combinations we actually intend to measure.
# Adding a registry entry never implicitly multiplies unrelated experiments.
# Omitted test families select nothing; only declare nonempty selections.
let
  basic = [ "minimal" "handmade" ];
  handmadeOptimisations = builtins.attrNames (import ../minimal-build-profiles.nix).handmadeOptimisations;
  both = [ "device" "simulator" ];
  allTargets = builtins.attrNames (import ../minimal-build-profiles.nix).handmade.targets;
  sim = [ "simulator" ];
  sources = import ./sources.nix;
  versions = builtins.attrNames sources.llvmReleases;
  compilerRegistry = import ./compilers.nix;
  compilerNames = executables: builtins.filter (name:
    let d = compilerRegistry.${name}; in builtins.elem "linux" d.hosts
      && builtins.elem d.executable executables
  ) (builtins.attrNames compilerRegistry);
  sdks = import ../sdks.nix;
  sdkNames = predicate: builtins.filter (name:
    !(sdks.${name} ? stubPreparation) && predicate sdks.${name}) (builtins.attrNames sdks);
  native = apps: targets: linkers: {
    inherit apps targets linkers; sdks = [ "apple" ]; compilers = [ "apple-clang" ];
  };
  linux = sdks: targets: linkers: {
    inherit sdks targets linkers; apps = basic; compilers = [ "llvm22-clang" ];
  };
  sdkReleases = names: map (sdk: linux [ sdk ] sdks.${sdk}.targets [ "llvm22-upstream" "cctools" ]) names;
  suites = apps: sdks: {
    inherit apps sdks; targets = [ "device" ];
    compilers = [ "llvm22-clang" ]; linkers = [ "llvm22-upstream" ];
  };
  linkerRegistry = import ./linkers.nix;
  linkerNames = predicate: builtins.filter (name: predicate linkerRegistry.${name}) (builtins.attrNames linkerRegistry);
  lldVariants = linkerNames (d: d.executable == "ld64.lld" && builtins.elem "linux" d.hosts);
  suite = import ./lit-suite.nix;
  macho = linker: llvm: tests: { inherit linker llvm tests; project = "lld"; directory = "MachO"; };
  cross = names: map (linker: macho linker suite.commonVersion suite.tests) names;
  # Only version-matched tests need a source pin for the selected linker.
  matching = tests: names: map (linker: macho linker linkerRegistry.${linker}.version tests)
    (builtins.filter (linker: builtins.hasAttr linkerRegistry.${linker}.version suite.matching) names);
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
    (linux [ "scalino-ios" ] allTargets [ "llvm22" "llvm22-upstream" "cctools" ])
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
    ((linux [ "scalino-ios" ] allTargets [ "llvm22-upstream" ]) // {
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
  # Opt-in only: reproduce the proven Mold writer configuration against native ld.
  mold-metadata-compatibility = {
    applications = [
      ((linux [ "minidarwin-21" ] both [ "mold" "mold-apple-metadata-compat" ]) // { apps = [ "handmade" ]; })
      ((linux [ "minidarwin-21-retargeted" "minidarwin-21-aligned" ] both
        [ "mold-apple-metadata-compat" ]) // { apps = [ "handmade" ]; })
    ];
  };
  # Fixed-component controls use the same fixture, explicit open compiler
  # metadata, and the same verified public SDK recipe on either host.
  component-isolation = {
    applications = [
      ((linux [ "minidarwin-21-aligned" ] both [ "llvm22-upstream" "mold" ]) // { apps = [ "handmade" ]; })
      ((linux [ "minidarwin-21-aligned" ] both [ "llvm22-upstream" ]) // {
        apps = [ "handmade" ]; compilers = [ "llvm21-clang" ];
      })
      ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // { apps = [ "handmade" ]; })
      {
        apps = [ "handmade" ]; targets = both;
        sdks = [ "apple" "minidarwin-21-aligned-macos" ];
        compilers = [ "llvm22-clang-macos" ]; linkers = [ "llvm22-upstream-macos" ];
      }
    ];
  };
  # Deliberate relinks are separate from the fresh compilation cases.
  shared-object-linking = {
    applications = [
      ((linux [ "minidarwin-21-aligned" ] both [ "mold-apple-metadata-compat" "llvm22-upstream" ]) // { apps = [ "handmade" ]; })
    ];
  };
  # One common cross-implementation control, including negative SDK fixtures.
  sdk-comparison = {
    applications = [
      (linux (sdkNames (d: d.host == "linux")) allTargets [ "llvm22-upstream" ])
    ];
  };
  framework-headers = {
    applications = map (sdk:
      (linux [ sdk ] sdks.${sdk}.targets [ "llvm22-upstream" ]) // {
        apps = [ "handmade" "handmade-uikit" "bazel-minimal" ];
      }) [
        "apple-oss-blocks" "apple-oss-commoncrypto" "apple-oss-cctools-headers"
        "apple-oss-dyld-headers" "apple-oss-corefoundation" "swift-corefoundation"
        "apple-oss-iokituser" "graphics-gd-ios" "graphics-gd-macos"
        "xenolith-open-overlay" "anyfs-frameworks" "omarchy-headers" "apple-oss-objc4"
      ];
  };
  alternative-linkers = {
    applications = [
      (linux [ "minidarwin-21" ] both
        (linkerNames (d: builtins.elem "linux" d.hosts && d.executable != "ld64.lld"
          && !(d ? emulatedToolIdentity))))
    ];
    regressions = map (linker: { inherit linker; compiler = "llvm22-clang"; })
      (linkerNames (d: builtins.elem "linux" d.hosts && d.executable == "aarch64-apple-darwin14-ld"));
  };
  alternative-compilers = {
    applications = [
      ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
        apps = [ "handmade" ]; compilers = compilerNames [ "tcc" ];
      })
      ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
        apps = [ "minimal-c" ]; compilers = compilerNames [ "cproc-qbe" ];
      })
      ((linux [ "minidarwin-21" ] sim [ "llvm22-upstream" ]) // {
        apps = [ "minimal" ]; compilers = compilerNames [ "nasm" "yasm" ];
      })
      ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
        apps = [ "minimal" ]; compilers = compilerNames [ "rsasm" ];
      })
    ];
  };
  # Isolate SDK versions from compiler versions; no full Cartesian product.
  open-darwin-sdks = {
    applications = sdkReleases
      (sdkNames (d: (d.repo or null) == sources.sdkReleases.osxcross-open.repo)
        ++ [ "bitten-darwin" "darling" ]);
  };
  minidarwin-releases = {
    applications = sdkReleases
      (sdkNames (d: (d.repo or null) == sources.sdkReleases.minidarwin.repo));
  };
  zig-sdks = {
    applications = [ (linux (sdkNames (d: (d.assembly.kind or null) == "layout" && d.assembly ? nixpkgs)) both [ "llvm22-upstream" "cctools" ]) ];
  };
  zig-compilers = {
    applications = [
      ((linux [ "minidarwin-21" "scalino-ios" ] both [ "llvm22-upstream" ]) // {
        apps = [ "handmade" "zig-c" ]; compilers = compilerNames [ "zig" ];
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
  # Explicitly focused full suite catalog; routine selections remain narrower.
  llvm-test-suite = {
    applications = [ (suites (builtins.attrNames (import ./compiler-suites.nix))
      [ "minidarwin-21" "scalino-ios" ]) ];
  };
  # Original synthetic LLVM stub: a negative control, not SDK qualification.
  llvm-sdk-fixture = {
    applications = [ (linux [ "llvm22-simulator-fixture" ] [ "simulator" "simulator-arm64" ] [ "llvm22-upstream" "llvm22" ]) ];
  };
  # No local Xcode project generation or alternate Swift build route.
  isim-samples = {
    applications = [ ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // {
      apps = let catalog = import ./apps.nix; in builtins.filter (name:
        let a = catalog.${name}; in (a.sourceKey or null) == "isim"
          && builtins.match "isim/samples/.+" (a.directory or "") != null
      ) (builtins.attrNames catalog);
    }) ];
  };
  optimisation = {
    applications = [
      ((linux [ "minidarwin-21" ] both [ "llvm22-upstream" ]) // {
        apps = handmadeOptimisations;
      })
      ((linux [ "scalino-ios" ] allTargets [ "llvm22-upstream" ]) // {
        apps = handmadeOptimisations;
        compilers = [ "llvm22-clang" "zig16-cc" "zig17-cc" ];
      })
    ];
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
  smoke = { applications = applications.smoke; };
  full = { applications = applications.full; regressions = cross [ "llvm22" ] ++ matching suite.tests [ "llvm22" "llvm22-upstream" ]; };
  experimental = {
    # Explicit routine scope: registering a new research suite never enables it.
    applications = applications.experimental ++ [
      (suites [ "llvm-c" ] [ "minidarwin-21" ])
      (suites [ "llvm-cxx" "llvm-float" ] [ "minidarwin-21" "scalino-ios" ])
      ((suites [ "llvm-float" ] [ "minidarwin-21" ]) // {
        compilers = [ "llvm21-clang" ]; linkers = [ "llvm21-upstream" ];
      })
      ((suites [ "llvm-float" ] [ "minidarwin-21" ]) // {
        compilers = [ "llvm23-clang" ]; linkers = [ "llvm23-upstream" ];
      })
      ((suites [ "llvm-float" ] [ "scalino-ios" ]) // { targets = [ "simulator-arm64" ]; })
    ];
    regressions = cross lldVariants
      ++ matching suite.tests lldVariants ++ [{ linker = "cctools"; compiler = "llvm22-clang"; }];
  };
}
