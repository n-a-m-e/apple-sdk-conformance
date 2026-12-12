{ pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux, inputs ? {} }:
let
  plan = scope: import ./plan.nix { inherit scope; experiment = if scope == "focused" then active else null; };
  scopes = [ "smoke" "full" "experimental" ];
  sample = import ./plan.nix { scope = "focused"; experiment = import ../experiment.example.nix; };
  active = import ./experiment.nix;
  registryChecks = import ./check-registry.nix;
  sampleRegistry = import ./registry.nix { experiment = import ../experiment.example.nix; };
  regressionOnly = import ./plan.nix { scope = "focused"; experiment = { schema = 1; name = "regression-only"; hypothesis = "Test the focused lit-only selector"; cases = []; regressions = [ { linker = "llvm22"; tests = [ "arch.s" "uuid.s" ]; } ]; }; };
  ids = p: map (c: c.id) p.cases ++ map (c: c.id) p.regressionCases;
  subset = a: b: builtins.all (id: builtins.elem id (ids b)) (ids a);
  # Exercise the exact same planner on all profiles; no package or application builds.
  inherit (pkgs) lib;
  packagesFor = experiment: import ./packages.nix {
    system = "x86_64-linux"; inherit pkgs inputs;
    registry = import ./registry.nix { inherit experiment; };
  };
  packages = packagesFor null;
  covers = experiment: p: builtins.all (name: builtins.hasAttr name (packagesFor experiment)) p.dependencies;
  # Nixpkgs' native test runner evaluates named tests and returns differences.
  rejects = value: !(builtins.tryEval (builtins.deepSeq value true)).success;
  testCases = {
    testSmokeSubsetOfFull = { expr = subset (plan "smoke") (plan "full"); expected = true; };
    testFullSubsetOfExperimental = { expr = subset (plan "full") (plan "experimental"); expected = true; };
    testScopeCoverageAndShards = { expr = builtins.all (s: let p = plan s; in
  builtins.all (m: builtins.length m.include <= 256) [ p.references p.candidates p.regressions ]
  && builtins.all (shard: builtins.length shard.caseIds > 0) p.shards
  && builtins.sort builtins.lessThan (builtins.concatMap (shard: shard.caseIds) p.shards) == builtins.sort builtins.lessThan (ids p)
) scopes; expected = true; };
    testFocusedSelection = { expr = sample.counts.applications == 3 && sample.counts.regressions == 0; expected = true; };
    testExplicitPatchOrder = { expr = map (p: p.path) sampleRegistry.linkers.llvm22-unwind.patches == [ "patches/llvm-18-runtime-includes.patch" "patches/llvm-22-compact-unwind.patch" ]; expected = true; };
    testRuntimeSelection = { expr = sampleRegistry.linkers.llvm22-unwind.runtime == { CG_COMPACT_LAST_UNWIND = "8"; }; expected = true; };
    testRegistryContracts = { expr = builtins.deepSeq registryChecks true; expected = true; };
    testSampleName = { expr = sample.experiment.name == "llvm-unwind"; expected = true; };
    testRegressionOnlySelection = { expr = regressionOnly.counts.applications == 0 && regressionOnly.counts.regressions == 1; expected = true; };
    testRegressionOnlyHasNoApplications = { expr = regressionOnly.references.include == [] && regressionOnly.candidates.include == []; expected = true; };
    testRegressionReplicaCount = { expr = builtins.length regressionOnly.regressions.include == 2; expected = true; };
    testFocusedUpstreamSelection = {
      expr = let
        focusedSuite = tests: import ./plan.nix { scope = "focused"; experiment = {
          schema = 1; name = "upstream-selection"; hypothesis = "Select pinned upstream tests directly";
          cases = []; regressions = [{ linker = "llvm22"; inherit tests; }];
        }; };
      in (builtins.head (focusedSuite [ "platform-version.s" ]).regressionCases).tests == [ "platform-version.s" ]
        && rejects (focusedSuite [ "../outside.s" ])
        && rejects (focusedSuite [ "Inputs/fixture.s" ]);
      expected = true;
    };
    testNativeDirectoryDiscovery = {
      expr = let
        focusedSuite = extra: import ./plan.nix { scope = "focused"; experiment = {
          schema = 1; name = "discovery"; hypothesis = "Discover the complete pinned Mach-O suite";
          cases = []; regressions = [{ linker = "llvm22"; discover = true; } // extra];
        }; };
        row = builtins.head (focusedSuite {}).regressionCases;
      in row.discover && row.tests == null
        && rejects (focusedSuite { tests = [ "arch.s" ]; });
      expected = true;
    };
    testUpstreamCMakeSite = {
      expr = builtins.all (scope: let p = plan scope; in builtins.all (row:
        let v = row.source.inspectVersion; in builtins.all (name:
          builtins.elem name p.dependencies && builtins.hasAttr name packages)
          [ ("lld-site-llvm-dev-" + v) ("lld-site-tblgen-" + v) ("lld-site-shell-" + v) ])
        (builtins.filter (row: row.suite == "upstream-macho") p.regressionCases)) scopes;
      expected = true;
    };
    testCompilerSuiteSharesRegressionWorkers = {
      expr = let
        p = import ./plan.nix { scope = "focused"; experiment = {
          schema = 1; name = "compiler-suite"; hypothesis = "Reuse the common worker";
          compilerSuites = [ "llvm-test-suite" ];
        }; };
        row = builtins.head p.regressionCases;
      in p.cases == [] && row.suite == "compiler-suite"
        && row.discover && row.tests == null && !(row ? executable) && !(row ? buildTarget)
        && builtins.length p.regressions.include == 2
        && builtins.elem "compiler-suite-tools" p.dependencies
        && builtins.elem row.toolchain p.dependencies
        && builtins.hasAttr row.toolchain packages
        && builtins.elem "sdk-minidarwin-device" p.dependencies;
      expected = true;
    };
    testMoldUsesAppleReference = {
      expr = let p = plan "smoke"; mold = builtins.filter (c: c.linker == "mold") p.cases;
      in mold != [] && builtins.all (c: c.host == "linux" && c.patched
        && builtins.any (n: n.id == c.ref && n.linker == "apple-modern" && n.reference && !n.patched) p.cases) mold;
      expected = true;
    };
    testDefaultProjectPatchesAreDiagnostic = {
      expr = let p = plan "full"; patched = builtins.filter (c: c.linker == "llvm22") p.cases;
      in patched != [] && builtins.all (c: c.patched) patched
        && builtins.all (c: !c.patched) (builtins.filter (c: c.linker == "llvm22-upstream") sample.cases);
      expected = true;
    };
    testOfficialUsesCommonWorkers = {
      expr = let
        p = import ./plan.nix { scope = "focused"; experiment = {
          schema = 1; name = "native-apps"; hypothesis = "Independent upstream native application builds";
          officialApps = builtins.attrNames (import ./official-references.nix);
        }; };
      in builtins.length p.cases == builtins.length (builtins.attrNames (import ./official-references.nix))
        && builtins.length p.references.include == 2 * builtins.length p.cases
        && builtins.all (c: c.reference && c.official && c.ref == c.id) p.cases
        && p.candidates.include == [] && p.regressions.include == [];
      expected = true;
    };
    testClassicUsesCommonWorkers = {
      expr = let p = import ./plan.nix { scope = "focused"; experiment = {
        schema = 1; name = "classic"; hypothesis = "Run upstream classic linker tests";
        regressions = [ { linker = "cctools"; } ];
      }; }; row = builtins.head p.regressionCases;
      in p.cases == [] && row.suite == "classic-ld64"
        && builtins.length p.regressions.include == 2
        && builtins.all (n: builtins.elem n p.dependencies && builtins.hasAttr n packages)
          [ "cctools" "llvm22-clang" "lit-llvm-22" "classic-test-tools" ];
      expected = true;
    };
    testDeclaredRegressionScopes = {
      expr = let
        declared = import ./regression-scenarios.nix;
        counts = map (scope: builtins.length (plan scope).regressionCases) scopes;
        expected = map (index: builtins.length (builtins.concatMap (s: declared.${s}) (lib.take (index + 1) scopes))) [ 0 1 2 ];
      in counts == expected;
      expected = true;
    };
    testRegressionSelections = {
      expr = let catalog = import ./lit-suite.nix; in
        builtins.all (c: c.tests == (if c.mode == "matching" then catalog.tests ++ catalog.matchingAdditional else catalog.tests))
          (plan "experimental").regressionCases;
      expected = true;
    };
    testUntriedSdkLinkerCombinationAllowed = {
      expr = let p = import ./plan.nix { scope = "focused"; experiment = {
        schema = 1; name = "untried"; hypothesis = "Measure a new SDK/linker combination";
        cases = [{ app = "handmade"; target = "simulator"; sdk = "tinygo-macos"; compiler = "llvm22-clang"; linker = "llvm23"; }];
      }; }; in builtins.length p.cases == 2 && builtins.elem "sdk-tinygo-macos-simulator" p.dependencies;
      expected = true;
    };
    testInvalidExplicitScenarioRejected = {
      expr = rejects (import ./plan.nix {
        scope = "focused";
        experiment = {
          schema = 1; name = "invalid-target"; hypothesis = "Reject an unsupported fixture target";
          cases = [{ app = "handmade-uikit"; target = "device"; sdk = "apple"; compiler = "apple-clang"; linker = "apple-modern"; }];
        };
      });
      expected = true;
    };
    testRoutineCompilerAndLinkerControls = {
      expr = let
        rows = (plan "experimental").cases;
        versions = builtins.attrNames (import ./sources.nix).llvmReleases;
        has = compiler: linker: app: target: builtins.any (c:
          c.sdk == "minidarwin" && c.compiler == compiler && c.linker == linker && c.app == app && c.target == target) rows;
        both = compiler: linker: builtins.all (app: builtins.all (target: has compiler linker app target) [ "device" "simulator" ]) [ "minimal" "handmade" ];
      in builtins.all (v: both ("llvm" + v + "-clang") "llvm22-upstream"
        && both "llvm22-clang" ("llvm" + v + "-pristine")
        && both "llvm22-clang" (if v == "17" then "llvm17" else "llvm" + v + "-upstream")) versions
        && both "llvm22-clang" "mold-upstream";
      expected = true;
    };
    testSelectedSourcesAreDependencies = {
      expr = builtins.all (scope: let p = plan scope; in
        builtins.all (c: builtins.elem ("source-" + c.appDefinition.sourceKey) p.dependencies)
          (builtins.filter (c: !c.reference && c.appDefinition ? sourceKey) p.cases)
        && builtins.all (c: builtins.elem ("source-" + c.source.sourceKey) p.dependencies)
          p.regressionCases) scopes;
      expected = true;
    };
    testNativePackageNamesCoverPlans = {
      expr = builtins.all (covers null) (map plan scopes ++ [ regressionOnly ])
        && covers (import ../experiment.example.nix) sample
        && (active == null || covers active (plan "focused"));
      expected = true;
    };
    testInvalidPatchVariants = {
      expr = let
        variant = extra: import ./registry.nix { experiment = {
          schema = 1; name = "invalid-patch"; hypothesis = "Reject malformed patch inputs";
          variants.linkers.invalid = { base = "llvm22-upstream"; } // extra;
        }; };
      in rejects (variant { patches = [ "patches/nonexistent.patch" ]; })
        && rejects (variant { patches = [ "patches/llvm-22-compact-unwind.patch" "patches/llvm-22-compact-unwind.patch" ]; })
        && rejects (variant { runtime.CG_COMPACT_LAST_UNWIND = "8"; })
        && rejects (variant { patches = [ "patches/llvm-22-compact-unwind.patch" ]; runtime.CG_COMPACT_LAST_UNWIND = "999"; })
        && rejects (variant { patches = [ "patches/llvm-22-compact-unwind.patch" ]; runtime.PATH = "1"; });
      expected = true;
    };
    testUpstreamControl = {
      expr = let d = (import ./registry.nix { experiment = null; }).linkers.llvm22-upstream; in [ d.patches d.runtime ];
      expected = [ [] {} ];
    };
    testDependenciesUnique = {
      expr = builtins.all (scope: let p = plan scope; in p.dependencies == lib.unique p.dependencies) scopes;
      expected = true;
    };
  };
  failures = lib.debug.runTests testCases;
in
if failures != [] then throw ("Structural tests failed: " + builtins.toJSON failures) else
{ schema = 2; tests = builtins.attrNames testCases; passed = builtins.length (builtins.attrNames testCases); scopes = map (s: { scope = s; inherit (plan s) counts; }) scopes;
  inherit registryChecks;
  focusedExample = sample.counts;
  activeExperiment = if active == null then null else (plan "focused").counts;
}
