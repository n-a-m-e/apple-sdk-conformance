let
  plan = scope: import ./plan.nix { inherit scope; };
  scopes = [ "smoke" "full" "experimental" ];
  sample = import ./plan.nix { scope = "focused"; experiment = import ../experiment.example.nix; };
  active = import ./experiment.nix;
  registryChecks = import ./check-registry.nix;
  sampleRegistry = import ./registry.nix { experiment = import ../experiment.example.nix; };
  regressionOnly = import ./plan.nix { scope = "focused"; experiment = { schema = 1; name = "regression-only"; hypothesis = "Test the focused lit-only selector"; cases = []; regressions = [ { linker = "llvm22"; tests = [ "arch.s" "uuid.s" ]; shards = 2; } ]; }; };
  ids = p: map (c: c.id) (builtins.filter (c: c.selected) p.cases) ++ map (c: c.id) p.regressionCases;
  subset = a: b: builtins.all (id: builtins.elem id (ids b)) (ids a);
  # Exercise the exact same planner on all profiles; no package or application builds.
  lib = (builtins.getFlake (import ./sources.nix).nixpkgs).lib;
  # Nixpkgs' native test runner evaluates named tests and returns differences.
  rejects = value: !(builtins.tryEval (builtins.deepSeq value true)).success;
  testCases = {
    testSmokeSubsetOfFull = { expr = subset (plan "smoke") (plan "full"); expected = true; };
    testFullSubsetOfExperimental = { expr = subset (plan "full") (plan "experimental"); expected = true; };
    testScopeCoverageAndShards = { expr = builtins.all (s: let p = plan s; in
  builtins.all (m: builtins.length m.include <= 256) [ p.references p.original p.aligned p.regressions ]
  && builtins.all (id: builtins.elem id (ids p)) p.mandatory
  && builtins.all (shard: builtins.length shard.caseIds > 0) p.shards
  && builtins.all (c: c.selected == (c.reasons == [])) p.cases
) scopes; expected = true; };
    testFocusedSelection = { expr = sample.counts.selected == 3 && sample.counts.considered == 3 && sample.counts.regressions == 0; expected = true; };
    testFeaturePrerequisites = { expr = sampleRegistry.linkers.llvm22-unwind.compatibility == [ "runtime-includes" "compact-unwind" ]; expected = true; };
    testRuntimeSelection = { expr = sampleRegistry.linkers.llvm22-unwind.runtime == { CG_COMPACT_LAST_UNWIND = "8"; }; expected = true; };
    testRegistryContracts = { expr = builtins.deepSeq registryChecks true; expected = true; };
    testSampleName = { expr = sample.experiment.name == "llvm-unwind"; expected = true; };
    testRegressionOnlySelection = { expr = regressionOnly.counts.selected == 0 && regressionOnly.counts.regressions == 1; expected = true; };
    testRegressionOnlyHasNoApplications = { expr = regressionOnly.references.include == [] && regressionOnly.original.include == [] && regressionOnly.aligned.include == []; expected = true; };
    testRegressionReplicaCount = { expr = builtins.length regressionOnly.regressions.include == 2; expected = true; };
    testNativeLitShards = { expr = (builtins.head regressionOnly.regressionCases).numShards == 2; expected = true; };
    testDeclaredRegressionScopes = {
      expr = map (scope: builtins.length (plan scope).regressionCases) scopes;
      expected = [ 0 3 11 ];
    };
    testMatchingLLVM22Control = { expr = builtins.elem "lit-llvm22-upstream-matching" (ids (plan "full")); expected = true; };
    testMatchingLLVM23 = { expr = builtins.elem "lit-llvm23-matching" (ids (plan "experimental")); expected = true; };
    testMatchingSuiteCoverage = {
      expr = let
        catalog = builtins.fromJSON (builtins.readFile ../tests/upstream-macho/suite.json);
        rows = builtins.filter (c: c.mode == "matching") (plan "experimental").regressionCases;
      in builtins.length rows >= 4 && builtins.all (c:
        c.tests == catalog.tests ++ catalog.matchingAdditional
        && builtins.elem "lc-dyld-exports-trie.yaml" c.tests
        && builtins.elem "arm64-reloc-got-load.s" c.tests) rows;
      expected = true;
    };
    testCrossVersionSuiteUnchanged = {
      expr = builtins.all (c: c.mode != "cross18" || c.tests == [ "arch.s" "uuid.s" "headerpad.s" "weak-binding.s" ]) (plan "experimental").regressionCases;
      expected = true;
    };
    testRoutineOriginalInputsOnly = { expr = builtins.all (scope: builtins.all (c: c.alignment == "original" && c.identity != "synthetic") (plan scope).cases) scopes; expected = true; };
    testNoUnrequestedCartesianRows = { expr = builtins.all (scope: (plan scope).counts.excluded == 0) scopes; expected = true; };
    testRecoveredClassicRoutes = { expr = builtins.all (sdk: builtins.elem ("handmade-simulator-" + sdk + "-llvm22-clang-cctools-original") (ids (plan "full"))) [ "scalino" "puredarwin" "zig-darwin-full" "tinygo-macos" ]; expected = true; };
    testNativeFrameworkFixtures = { expr = builtins.all (c: !c.selected || c.app == "minimal" || c.app == "handmade" || (c.reference && c.target == "simulator" && c.linker == "apple-modern")) (plan "experimental").cases; expected = true; };
    testUnknownPatchRejected = {
      expr = rejects ((import ./compatibility.nix).resolve { kind = "lld"; version = "22"; } [ "nonexistent-feature" ]);
      expected = true;
    };
    testRuntimeWithoutFeatureRejected = {
      expr = rejects ((import ./compatibility.nix).runtime [] { CG_COMPACT_LAST_UNWIND = "8"; });
      expected = true;
    };
    testDuplicatePatchRejected = {
      expr = rejects ((import ./compatibility.nix).resolve { kind = "lld"; version = "22"; } [ "compact-unwind" "compact-unwind" ]);
      expected = true;
    };
    testInvalidRuntimeValueRejected = {
      expr = rejects ((import ./compatibility.nix).runtime [ "compact-unwind" ] { CG_COMPACT_LAST_UNWIND = "999"; });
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
