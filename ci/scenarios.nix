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
  baseline = sources.newestLLVM;
  # Only explicit historical Mold controls retain the original release.
  # Routine and generic controls use the catalog.
  historicalLLVM = "22";
  clang = version: "llvm" + version + "-clang";
  lld = version: "llvm" + version + "-upstream";
  patched = version: "llvm" + version;
  baselineCompiler = clang baseline;
  baselineLinker = lld baseline;
  compilerRegistry = import ./compilers.nix;
  compilerNames = executables: builtins.filter (name:
    let d = compilerRegistry.${name}; in builtins.elem "linux" d.hosts
      && builtins.elem d.executable executables
  ) (builtins.attrNames compilerRegistry);
  zigCompilers = compilerNames [ "zig" ];
  openCompilers = map clang versions;
  sdks = import ../sdks.nix;
  mini = sources.newestMiniDarwinSDK;
  miniTargets = sdks.${mini}.targets;
  zigSDK = sources.newestZigSDK;
  sdkNames = predicate: builtins.filter (name:
    builtins.elem "linux" sdks.${name}.hosts && !(sdks.${name} ? stubPreparation) && predicate sdks.${name}) (builtins.attrNames sdks);
  linux = sdks: targets: linkers: {
    inherit sdks targets linkers; hosts = [ "linux" ]; apps = basic; compilers = [ baselineCompiler ];
  };
  sdkReleases = names: map (sdk: linux [ sdk ] sdks.${sdk}.targets [ baselineLinker "cctools" ]) names;
  appRegistry = import ./apps.nix;
  appNames = predicate: builtins.filter (name: predicate appRegistry.${name}) (builtins.attrNames appRegistry);
  isimProjects = directory: map (app:
    (linux [ "isim" ] appRegistry.${app}.targets [ baselineLinker ]) // { apps = [ app ]; }
  ) (appNames (a: a.kind == "xcode-project" && (a.sourceKey or null) == "isim"
    && builtins.match ("isim/" + directory + "/.+") (a.directory or "") != null));
  linkerRegistry = import ./linkers.nix;
  linkerNames = predicate: builtins.filter (name: predicate linkerRegistry.${name}) (builtins.attrNames linkerRegistry);
  lldVariants = linkerNames (d: d.executable == "ld64.lld" && builtins.elem "linux" d.hosts);
  alternativeLinkers = linkerNames (d: builtins.elem "linux" d.hosts
    && d.executable != "ld64.lld" && !(d ? emulatedToolIdentity));
  directAlternatives = builtins.filter (name:
    (linkerRegistry.${name}.clangLinkInterface or null) == "darwin") alternativeLinkers;
  suite = import ./lit-suite.nix;
  macho = linker: llvm: tests: { inherit linker llvm tests; project = "lld"; directory = "MachO"; };
  cross = names: map (linker: macho linker suite.commonVersion suite.tests) names;
  # Matching means the exact upstream source release, not just a major
  # version label. Cross-version tests need no candidate release metadata.
  matching = tests: names: map (linker: macho linker linkerRegistry.${linker}.version tests)
    (builtins.filter (linker: let d = linkerRegistry.${linker}; in
      d ? version && d ? release && builtins.hasAttr d.version suite.matching
      && suite.matching.${d.version}.release == "llvmorg-" + d.release) names);
  # Let the pinned upstream lit site discover its actual tests. Do not
  # maintain release allowlists or assume identical filenames across releases.
  clangDirectories = [ "CodeGen" "CodeGenObjC" "Driver" ];
  discover = project: directories: builtins.concatMap (llvm:
    map (directory: { inherit llvm project directory; tests = null; }
      // (if project == "clang" then { compiler = clang llvm; } else {})) directories
  ) suite.versions;
in {
  # Establish the native modern/classic contrast without public SDK or
  # compiler changes, including framework-bearing application fixtures.
  apple-linker-controls = {
    isolation = [{
      apps = basic ++ [ "minimal-c" "bazel-minimal" "handmade-uikit" ];
      targets = sdks.apple.targets; sdks = [ "apple" ]; hosts = [ "macos" ];
      compilers = [ "apple-clang" ];
      linkers = linkerNames (d: builtins.elem "macos" d.hosts && !(d ? package || d ? sourceKey));
    }];
  };
  # Compare the original fork, patched fork and merged upstream without porting patches.
  mold-comparison = {
    applications = map (sdk: linux [ sdk ] sdks.${sdk}.targets
      [ "mold" "mold-upstream" "mold-main-upstream" ]) [ mini "scalino-ios" ];
  };
  # Opt-in only: investigate the historically matching relink configuration
  # with fresh builds; the original relink evidence does not establish fresh parity.
  mold-metadata-compatibility = {
    applications = [
      ((linux [ "minidarwin-21" ] both [ "mold" "mold-apple-metadata-compat" ]) // {
        apps = [ "handmade" ]; compilers = [ (clang historicalLLVM) ];
      })
      ((linux [ "minidarwin-21-retargeted" "minidarwin-21-aligned" ] both
        [ "mold-apple-metadata-compat" ]) // {
        apps = [ "handmade" ]; compilers = [ (clang historicalLLVM) ];
      })
    ];
  };
  # Fixed-component controls use the same fixture, explicit open compiler
  # metadata, and the same verified public SDK recipe on either host.
  component-isolation = {
    # Matched toolchains across hosts for every pinned release.
    isolation = builtins.concatMap (version:
      map (selection: {
        apps = [ "handmade" ]; targets = miniTargets;
        compilers = [ (clang version) ]; linkers = [ (lld version) ];
      } // selection) [
        { hosts = [ "linux" "macos" ]; sdks = [ mini ]; }
        { hosts = [ "macos" ]; sdks = [ "apple" ]; }
      ]) versions ++ [
      ((linux [ mini ] miniTargets [ baselineLinker "mold" ]) // { apps = [ "handmade" ]; })
      ((linux [ mini ] miniTargets [ baselineLinker ]) // {
        apps = [ "handmade" ]; compilers = openCompilers;
      })
      ((linux [ "isim" ] sdks.isim.targets [ baselineLinker ]) // { apps = [ "handmade" ]; })
    ];
  };
  # The original and two explicitly prepared r21 variants share one
  # archive. Use an ordinary upstream linker, not metadata emulation.
  sdk-stub-differences = let
    control = (linux [ "minidarwin-21" "minidarwin-21-retargeted" "minidarwin-21-aligned" ]
      sdks."minidarwin-21".targets [ baselineLinker ]) // { apps = [ "handmade" ]; };
  in {
    isolation = [ (control // { hosts = [ "linux" "macos" ]; }) ];
    # Within Linux, hold the independently verified object fixed while
    # changing the original/publicly prepared SDK used by the linker.
    sharedObjects = [ control ];
  };
  # Ordinary relinks use the original SDK, not a historically prepared variant.
  shared-object-linking = {
    sharedObjects = map (version:
      (linux [ mini ] miniTargets [ "mold" (lld version) ]) // {
        apps = [ "handmade" ]; compilers = [ (clang version) ];
      }) versions;
  };
  # Compare local and packaging patch effects at a fixed release and SDK.
  # Each group shares original objects only within its declared SDK/target.
  llvm-patch-differences = {
    sharedObjects = map (sdk:
      (linux [ sdk ] sdks.${sdk}.targets
        [ (patched baseline) baselineLinker (patched baseline + "-pristine") ]) // {
        apps = [ "handmade" ];
      }) [ mini "scalino-ios" ];
  };
  # Historical metadata emulation must be explicitly selected. It uses the
  # same shared-object machinery and retains its original experiment inputs.
  mold-metadata-relink = {
    sharedObjects = [
      ((linux [ "minidarwin-21-aligned" ] both [ "mold-apple-metadata-compat" (lld historicalLLVM) ]) // {
        apps = [ "handmade" ]; compilers = [ (clang historicalLLVM) ];
      })
    ];
  };
  # One common cross-implementation control, including negative SDK fixtures.
  sdk-comparison = {
    applications = map (sdk: linux [ sdk ] sdks.${sdk}.targets [ baselineLinker ])
      (sdkNames (_: true));
  };
  # Test the actual framework/header coverage of every public SDK,
  # including incomplete controls. Select only its declared target set.
  framework-headers = {
    applications = map (sdk:
      (linux [ sdk ] sdks.${sdk}.targets [ baselineLinker ]) // {
        apps = [ "handmade" "handmade-uikit" "bazel-minimal" ];
      }) (sdkNames (_: true));
  };
  # Keep framework-bearing fixtures and SDKs constant across matching
  # unmodified LLVM releases; the routine framework probe uses only baseline.
  framework-llvm-versions = {
    applications = builtins.concatMap (sdk: map (version:
      (linux [ sdk ] sdks.${sdk}.targets [ (lld version) ]) // {
        apps = [ "bazel-minimal" "handmade-uikit" ];
        compilers = [ (clang version) ];
      }) versions
    ) [ mini "scalino-ios" ];
  };
  # Framework-bearing payloads exercise native framework lookup, Objective-C
  # metadata and dynamic linkage beyond the basic C/assembly linker probes.
  framework-linkers = {
    applications = map (sdk:
      (linux [ sdk ] sdks.${sdk}.targets
        ([ (patched baseline) baselineLinker (patched baseline + "-pristine") ] ++ directAlternatives)) // {
        apps = [ "bazel-minimal" "handmade-uikit" ];
      }) [ mini "scalino-ios" ];
  };
  alternative-linkers = {
    applications = map (sdk: linux [ sdk ] sdks.${sdk}.targets alternativeLinkers)
      [ mini "scalino-ios" ];
    # The original Makefiles accept any direct Darwin linker and Clang.
    # Unsupported relocatable linking is a measured native test failure.
    regressions = builtins.concatMap (linker:
      map (compiler: { inherit compiler linker; }) openCompilers) directAlternatives;
  };
  alternative-compilers = {
    applications = builtins.concatMap (sdk:
      let
        triples = (import ../minimal-build-profiles.nix).handmade.targets;
        fixtures = { tcc = "handmade"; cproc-qbe = "minimal-c"; rsasm = "minimal";
          nasm = "minimal"; yasm = "minimal"; };
      in builtins.concatMap (compiler:
        let
          cc = compilerRegistry.${compiler};
          targets = builtins.filter (target: let
            arch = builtins.head (builtins.match "([^-]+)-.*" triples.${target});
          in builtins.elem arch (cc.architectures or [ arch ])) sdks.${sdk}.targets;
        in if targets == [] then [] else [
          ((linux [ sdk ] targets [ baselineLinker ]) // {
            apps = [ fixtures.${cc.executable} ]; compilers = [ compiler ];
          })
        ]) (compilerNames (builtins.attrNames fixtures))) [ mini "scalino-ios" ];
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
    applications = sdkReleases (map sources.zigSDKName sources.zigSDKVersions);
  };
  zig-compilers = {
    applications = builtins.concatMap (sdk:
      let control = linux [ sdk ] sdks.${sdk}.targets [ baselineLinker ]; in [
        (control // { apps = [ "handmade" "zig-c" ]; compilers = zigCompilers; })
        # Keep independent Clang controls for the original Zig C fixture.
        (control // { apps = [ "zig-c" ]; compilers = openCompilers; })
      ]) [ mini "scalino-ios" ];
  };
  # Compare Zig's native linker with the ordinary LLD route at the same
  # compiler release, keeping the original source and SDK fixed.
  zig-native-toolchains = {
    applications = builtins.concatMap (sdk:
      builtins.concatMap (compiler: let
        cc = compilerRegistry.${compiler};
        nativeLinkers = linkerNames (d: d.executable == "zig" && builtins.elem "linux" d.hosts
          && d.release == cc.release);
      in [ ((linux [ sdk ] sdks.${sdk}.targets (nativeLinkers ++ [ baselineLinker ])) // {
        apps = [ "minimal-c" "handmade" ]; compilers = [ compiler ];
      }) ]) zigCompilers
    ) [ mini "scalino-ios" ];
  };
  zig-embed = {
    applications = map (sdk: (linux [ sdk ] sdks.${sdk}.targets [ baselineLinker ]) // {
      apps = [ "zig-c-embed" ]; compilers = openCompilers ++ zigCompilers;
    }) [ mini "scalino-ios" ];
  };
  # Explicitly focused full suite catalog; routine selections remain narrower.
  llvm-test-suite = {
    applications = map (sdk:
      (linux [ sdk ] sdks.${sdk}.targets [ baselineLinker ]) // {
        apps = builtins.attrNames (import ./compiler-suites.nix);
      }) [ mini "scalino-ios" ]
      ++ map (version:
        (linux [ mini ] miniTargets [ (lld version) ]) // {
          apps = [ "llvm-float" ]; compilers = [ (clang version) ];
        }) versions;
  };
  # Hold the SDK and upstream float fixture constant while comparing LTO
  # modes on matching compiler/linker releases. Keep this sweep opt-in.
  llvm-lto-versions = {
    applications = map (version:
      (linux [ mini ] miniTargets [ (lld version) ]) // {
        apps = [ "llvm-lto-off" "llvm-lto-thin" "llvm-lto-full" ];
        compilers = [ (clang version) ];
      }) versions;
  };
  # Original synthetic LLVM stub: a negative control, not SDK qualification.
  llvm-sdk-fixture = {
    applications = map (version: {
      apps = basic; hosts = [ "linux" ]; targets = sdks.${"llvm" + version + "-simulator-fixture"}.targets;
      sdks = [ ("llvm" + version + "-simulator-fixture") ];
      compilers = [ (clang version) ]; linkers = [ (lld version) (patched version) ];
    }) suite.versions;
  };
  # Reproduce original resource-bearing bundles beyond the iSim-only routine
  # selection, including the resource-free fixture as a packaging control.
  bundle-resources = {
    applications = map (sdk:
      (linux [ sdk ] sdks.${sdk}.targets [ baselineLinker ]) // {
        apps = appNames (a: a.kind == "direct" && a ? resources);
      }) [ mini "scalino-ios" "isim" ];
  };
  # No local Xcode project generation or alternate Swift build route.
  isim-samples = {
    applications = isimProjects "samples";
  };
  isim-fixtures = {
    applications = isimProjects "tests/fixtures";
  };
  # Keep original projects and the pinned builder fixed while varying the
  # public SDK independently of the iSim distribution that builds them.
  isim-project-sdks = {
    applications = builtins.concatMap (sdk:
      builtins.concatMap (app: let
        targets = builtins.filter (target: builtins.elem target sdks.${sdk}.targets)
          appRegistry.${app}.targets;
      in if targets == [] then [] else [
        ((linux [ sdk ] targets [ baselineLinker ]) // { apps = [ app ]; })
      ]) (appNames (a: a.kind == "xcode-project" && (a.sourceKey or null) == "isim"))
    ) [ "isim" mini "scalino-ios" ];
  };
  optimisation = {
    applications = map (sdk: (linux [ sdk ] sdks.${sdk}.targets [ baselineLinker ]) // {
      apps = handmadeOptimisations; compilers = openCompilers ++ zigCompilers;
    }) [ mini "scalino-ios" ];
  };
  # Full native directory discovery, not another maintained test inventory.
  macho-discovery = {
    regressions = matching null lldVariants;
  };
  llvm-mc-versions = {
    regressions = discover "llvm" [ "MC/MachO" ];
  };
  llvm-macho-inspection = {
    regressions = discover "llvm" [ "tools/llvm-objdump/MachO" "tools/llvm-readobj/MachO" "tools/llvm-lipo" ];
  };
  llvm-codegen-versions = {
    regressions = discover "llvm" [ "CodeGen/AArch64" "CodeGen/X86" ];
  };
  clang-regression-versions = {
    regressions = discover "clang" clangDirectories;
  };
  # Fixed upstream test source, independently selected Clang executable.
  clang-cross-discovery = {
    regressions = builtins.concatMap (compiler: map (directory: {
      inherit compiler directory;
      llvm = suite.commonVersion; project = "clang"; tests = null;
    }) clangDirectories) openCompilers;
  };
  macho-cross-discovery = {
    regressions = map (linker: macho linker suite.commonVersion null)
      lldVariants;
  };
  smoke = {
    applications = [
      (linux [ mini ] miniTargets [ "mold" ])
    ];
  };
  full = {
    applications = [
      (linux [ mini ] miniTargets [ (patched baseline) "cctools" baselineLinker (patched baseline + "-pristine") "mold-upstream" ])
      (linux [ "isim" "ravynos" ] sim [ "mold" (patched baseline) "cctools" ])
      (linux [ "scalino" "puredarwin" zigSDK "tinygo-macos" ] both [ (patched baseline) "cctools" ])
      (linux [ "scalino-ios" ] allTargets [ (patched baseline) baselineLinker "cctools" ])
      ((linux [ "isim" ] sim [ baselineLinker ]) // { apps = [ "bazel-minimal" "handmade-uikit" ]; })
    ];
    regressions = cross [ (patched baseline) ] ++ matching suite.tests [ (patched baseline) baselineLinker ];
  };
  experimental = {
    # Explicit routine scope: registering a new research suite never enables it.
    applications = [
      ((linux [ "isim" ] sim [ baselineLinker ]) // { apps = [ "isim-pods" "isim-pods-debug" ]; })
      (linux [ mini ] miniTargets lldVariants)
      ((linux [ "isim" ] sim [ baselineLinker ]) // {
        apps = [ "raw-resource" "localized-fr" "localized-it" "settings-root" "settings-localized" ];
      })
      # Framework/header coverage probes; unsupported SDK contents are measured failures.
      ((linux [ mini ] miniTargets [ baselineLinker ]) // {
        apps = [ "bazel-minimal" "handmade-uikit" ];
      })
      ((linux [ "scalino-ios" ] allTargets [ baselineLinker ]) // {
        apps = [ "bazel-minimal" "handmade-uikit" ];
      })
      # Hold the SDK and linker constant to isolate compiler differences.
      ((linux [ mini ] miniTargets [ baselineLinker ]) // {
        compilers = openCompilers;
      })
      ((linux [ mini ] [ "device" ] [ baselineLinker ]) // { apps = [ "llvm-c" ]; })
      ((linux [ mini "scalino-ios" ] [ "device" ] [ baselineLinker ]) // { apps = [ "llvm-cxx" "llvm-float" ]; })
      ((linux [ "scalino-ios" ] [ "simulator-arm64" ] [ baselineLinker ]) // { apps = [ "llvm-float" ]; })
    ];
    regressions = cross lldVariants
      ++ matching suite.tests lldVariants ++ [{ linker = "cctools"; compiler = baselineCompiler; }];
  };
}
