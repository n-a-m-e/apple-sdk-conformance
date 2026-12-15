{ inputs, pkgs ? inputs.nixpkgs.legacyPackages.x86_64-linux }:
let
  inherit (pkgs) lib;
  targets = (import ../minimal-build-profiles.nix).handmade.targets;
  active = import ./experiment.nix;
  scopes = [ "smoke" "full" "experimental" ];
  example = import ../experiment.example.nix;
  resolve = scope: experiment: import ./plan.nix { inherit lib scope experiment; };
  scenarios = import ./scenarios.nix;
  baseRegistry = import ./registry.nix { experiment = null; };
  basePackages = import ./packages.nix {
    system = "x86_64-linux"; inherit pkgs inputs; registry = baseRegistry;
  };
  # Independent exhaustive oracle for unordered pairs; never use the
  # planner's grouping implementation to validate its own output.
  allPairs = rows: predicate: builtins.concatMap (a: lib.concatMap (b:
    lib.optional (a.id < b.id && predicate a b) { left = a.id; right = b.id; }
  ) rows) rows;
  pairKeys = pairs: lib.sort builtins.lessThan (map builtins.toJSON pairs);
  focusedNames = lib.subtractLists scopes (builtins.attrNames scenarios);
  # Check the native request contract for every plan, not individual
  # scenario names or a second list of expected upstream tests.
  regressionCoverage = entry: registry:
    let
      requests = builtins.concatMap (name: scenarios.${name}.regressions or []) entry.plan.selected
        ++ (if entry.experiment == null then [] else entry.experiment.regressions or []);
      cases = builtins.filter (c: !(c ? ref)) entry.plan.cases;
      suite = import ./lit-suite.nix;
      classic = builtins.fromJSON (builtins.readFile ../tests/ld64-regressions.json);
      sources = import ./sources.nix;
      requested = builtins.groupBy (r: builtins.toJSON (builtins.removeAttrs r [ "tests" ])) requests;
      key = c: builtins.toJSON (if c.suite == "lit" then {
        llvm = c.source.inspectVersion; inherit (c) project directory;
      } // lib.optionalAttrs (c ? linker) { inherit (c) linker; }
        // lib.optionalAttrs (c ? compiler) { inherit (c) compiler; }
      else { inherit (c) compiler linker; });
    in lib.sort builtins.lessThan (map key cases) == builtins.attrNames requested
      && builtins.all (c:
        let selected = requested.${key c}; in
        c.host == "linux" && (if c.suite == "lit" then
          c.source == suite.matching.${c.source.inspectVersion}
          && (if builtins.any (r: r.tests == null) selected then c.tests == null
              else c.tests != null && lib.sort builtins.lessThan c.tests == lib.uniqueStrings (builtins.concatMap (r: r.tests) selected))
        else c.suite == "classic-ld64" && c.tests == classic.tests
          && c.target == classic.target
          && c.source == { sourceKey = classic.source; uri = sources.uri classic.source;
            inherit (classic) release; inspectVersion = registry.compilers.${c.compiler}.llvmToolsVersion; })
      ) cases;
  # Check exact application selections, not hand-maintained scenario counts.
  applicationCoverage = entry: registry:
    let
      select = c: { inherit (c) app target sdk compiler linker host; };
      groups = builtins.concatMap (key:
        builtins.concatMap (name: scenarios.${name}.${key} or []) entry.plan.selected
        ++ (if entry.experiment == null then [] else entry.experiment.${key} or []))
        [ "applications" "isolation" "sharedObjects" ];
      requested = builtins.groupBy builtins.toJSON (builtins.concatMap (g: lib.mapCartesianProduct (c: c) {
        app = g.apps; target = g.targets; sdk = g.sdks; compiler = g.compilers; linker = g.linkers; host = g.hosts;
      }) groups ++ (if entry.experiment == null then [] else entry.experiment.cases or []));
      cases = builtins.filter (c: c ? ref) entry.plan.cases;
      reference = c: select c // {
        host = "macos"; sdk = "apple";
        compiler = "apple-clang";
        linker = let d = registry.linkers.${c.linker}; in
          if !(d ? package || d ? sourceKey) then c.linker else d.baseline or "apple-modern";
      };
      expected = lib.uniqueStrings (builtins.attrNames requested ++ map (c: builtins.toJSON (reference c))
        (builtins.filter (c: builtins.hasAttr (builtins.toJSON (select c)) requested) cases));
      actual = lib.sort builtins.lessThan (map (c: builtins.toJSON (select c)) (cases ++ entry.plan.excluded));
      byId = builtins.listToAttrs (map (c: { name = c.id; value = c; }) cases);
      sources = import ./sources.nix;
      fixtureMatches = c: let
        a = registry.apps.${c.app};
        direct = a.kind == "direct";
        suite = a.kind == "compiler-suite";
        expectedProducts = lib.optional direct "main.o" ++ [ "executable" ]
          ++ lib.optional (a.kind == "xcode-project" || a ? plist) "payload.tar";
        expectedFixture = builtins.removeAttrs a [
          "sourceKey" "metadataFlags" "targets" "compilerExecutables" "linkerExecutables"
        ] // lib.optionalAttrs (a ? file) {
          file = builtins.replaceStrings [ "{arch}" ]
            [ (builtins.head (lib.splitString "-" targets.${c.target})) ] a.file;
        };
        expectedProfile = {
          sdkVersion = (import ../minimal-build-profiles.nix).handmade.sdkVersion;
          metadataFlags = lib.optionals
            (builtins.any (argv: builtins.elem "{metadataFlags}" argv) registry.compilers.${c.compiler}.compileSteps)
            (a.metadataFlags or []);
        };
      in builtins.removeAttrs c.source [ "inspectVersion" ] == lib.optionalAttrs (a ? sourceKey) {
          inherit (a) sourceKey; uri = sources.uri a.sourceKey;
        }
        && (c.sdkDefinition or null) == registry.sdks.${c.sdk}
        && (if suite then (c.suite or null) == "compiler-suite"
          && c.directories == a.directories && c.flags == a.flags
          && !(c ? appDefinition) && !(c ? products)
        else !(c ? suite) && (c.appDefinition or null) == expectedFixture
          && (c.products or null) == expectedProducts)
        && (if direct then (c.profile or null) == expectedProfile else !(c ? profile));
    in actual == expected && builtins.all (c:
      fixtureMatches c && builtins.hasAttr c.ref byId
      && select byId.${c.ref} == reference c
      && byId.${c.ref}.ref == c.ref) cases;
  focusedPlans = map (scenario: let e = {
    name = scenario; hypothesis = "Structural check of focused selection";
    scenarios = [ scenario ];
  }; in { experiment = e; plan = resolve "focused" e; }) focusedNames;
  combined = let e = {
    name = "combined-focused";
    hypothesis = "Overlapping selections must share identical case identities";
    scenarios = focusedNames;
  }; in { experiment = e; plan = resolve "focused" e; };
  plans = map (scope: { experiment = null; plan = resolve scope null; }) scopes
    ++ [{ experiment = example; plan = resolve "focused" example; }]
    ++ focusedPlans ++ [ combined ]
    ++ lib.optional (active != null) { experiment = active; plan = resolve "focused" active; };
  validate = entry:
    let
      p = entry.plan;
      # Without component extensions the registry and native package set
      # are identical across scopes and focused selections.
      extended = entry.experiment != null && entry.experiment ? components;
      registry = if extended then import ./registry.nix { inherit (entry) experiment; } else baseRegistry;
      packages = if extended then import ./packages.nix {
        system = "x86_64-linux"; inherit pkgs inputs registry;
      } else basePackages;
      casesById = builtins.listToAttrs (map (c: { name = c.id; value = c; }) p.cases);
      shardHost = s: casesById.${builtins.head s.caseIds}.host;
      direct = c: (c.appDefinition.kind or null) == "direct";
      dependencyKey = c: builtins.toJSON [ c.sdk c.target c.compiler c.linker ];
      orderedShards = host: map (id: casesById.${id})
        (builtins.concatMap (s: s.caseIds) (builtins.filter (s: shardHost s == host) p.shards));
      locality = host: let
        rows = orderedShards host;
        directRows = builtins.filter direct rows;
        otherRows = builtins.filter (c: !direct c) rows;
        originalOther = builtins.filter (c: c.host == host && !direct c) p.cases;
        keys = map dependencyKey directRows;
      in rows == directRows ++ otherRows
        && otherRows == originalOther
        && keys == lib.sort builtins.lessThan keys;
      matrixCoverage = host: selected: matrix:
        let
          expected = builtins.concatMap (s: map (replica: {
            shard = s.id; inherit (s) runner; inherit replica;
          }) [ 1 2 ]) (builtins.filter (s: shardHost s == host) selected);
          keys = rows: lib.sort builtins.lessThan (map builtins.toJSON rows);
        in keys matrix.include == keys expected;
      relinkDirections = builtins.concatMap (pair: [
        { destination = pair.left; origin = pair.right; }
        { destination = pair.right; origin = pair.left; }
      ]) p.relinkPairs;
      relinkDestinations = map (r: r.destination) p.relinks;
      relinkShards = builtins.filter (s: builtins.any
        (id: builtins.elem id relinkDestinations) s.caseIds) p.shards;
    in
    builtins.deepSeq p true
    && regressionCoverage entry registry
    && applicationCoverage entry registry
    && builtins.all (row: row.reasons != []) p.excluded
    && (p.cases ++ p.excluded) != []
    && builtins.all (name: builtins.hasAttr name packages) p.dependencies
    # The worker checks actual Linux package requests against the archived
    # dependency list. Here check package existence and host-level roots.
    && (builtins.elem "worker-tools" p.dependencies) == builtins.any (c: c.host == "linux") p.cases
    && builtins.elem "verify-tools" p.dependencies
    && (builtins.any (c: c.host == "linux") p.cases || p.dependencies == [ "verify-tools" ])
    && builtins.all (c: builtins.isAttrs c.source) p.cases
    && builtins.all (c: builtins.elem c.host [ "linux" "macos" ]
      && (!(c ? sdk) || (builtins.elem c.host registry.sdks.${c.sdk}.hosts
        && c.triple == targets.${c.target}))
      && (c ? sdk || c.host == "linux")) p.cases
    && builtins.all (c: (!(c ? compiler) || (c.compilerDefinition == registry.compilers.${c.compiler}
      && builtins.elem c.host c.compilerDefinition.hosts))
      && (!(c ? linker) || (c.linkerDefinition == registry.linkers.${c.linker}
      && builtins.elem c.host c.linkerDefinition.hosts))) p.cases
    && builtins.all (c: !(c.source ? inspectVersion)
      || (builtins.hasAttr c.source.inspectVersion llvmReleases
        && (!(c ? compiler) || (c.suite or "") == "lit"
          || c.compilerDefinition.llvmToolsVersion == c.source.inspectVersion))) p.cases
    && builtins.all (c: (c.suite or "") != "compiler-suite"
      || (c.source ? inspectVersion) == (c.compilerDefinition ? package || c.compilerDefinition ? sourceKey)) p.cases
    && builtins.all (s: s.caseIds != []
      && builtins.all (id: casesById.${id}.host == shardHost s) s.caseIds) p.shards
    && locality "linux" && locality "macos"
    && matrixCoverage "linux" p.shards p.linux
    && matrixCoverage "macos" p.shards p.macos
    && matrixCoverage "linux" relinkShards p.relinkLinux
    && matrixCoverage "macos" relinkShards p.relinkMacos
    # Each distinct unordered compatible pair has exactly two directed jobs.
    && builtins.length p.relinkPairs == builtins.length
      (lib.uniqueStrings (map builtins.toJSON p.relinkPairs))
    && lib.sort builtins.lessThan (map (r: builtins.toJSON (builtins.removeAttrs r [ "id" ])) p.relinks)
      == lib.sort builtins.lessThan (map builtins.toJSON relinkDirections)
    && builtins.length p.relinks == builtins.length (lib.uniqueStrings (map (r: r.id) p.relinks))
    && builtins.all (pair: pair.left < pair.right) p.relinkPairs
    && builtins.all (r: let a = casesById.${r.destination}; b = casesById.${r.origin}; in
      a.app == b.app && a.target == b.target && a.source == b.source
      && (a.appDefinition.kind or null) == "direct"
      && (b.appDefinition.kind or null) == "direct") p.relinks;
  registryChecks = import ./check-registry.nix;
  llvmReleases = (import ./sources.nix).llvmReleases;
  baseline = (import ./sources.nix).newestLLVM;
  mini = (import ./sources.nix).newestMiniDarwinSDK;
  zigSDK = (import ./sources.nix).newestZigSDK;
  alternatives = builtins.filter (v: v != baseline) (builtins.attrNames llvmReleases);
  comparisonVersions = [ baseline ] ++ lib.take 2 alternatives;
  clang = v: "llvm" + v + "-clang";
  lld = v: "llvm" + v + "-upstream";
  baselineCompiler = clang baseline;
  baselineLinker = lld baseline;
  regressionVersion = (import ./lit-suite.nix).commonVersion;
  sample = resolve "focused" example;
  excludedSample = resolve "focused" (example // { cases = (example.cases or []) ++ [
    { app = "handmade"; sdk = "isim"; host = "linux"; target = "device"; compiler = baselineCompiler; linker = baselineLinker; }
  ]; });
  matrixExample = {
    name = "matrix-example"; hypothesis = "Select explicit dimensions without enumerating cases";
    applications = [{
      apps = [ "handmade" ]; targets = [ "device" "simulator" ]; hosts = [ "linux" ];
      sdks = [ mini "isim" ]; compilers = map clang comparisonVersions;
      linkers = [ baselineLinker ];
    }];
    # An overlapping exact case must not be measured twice.
    cases = [{ app = "handmade"; target = "device"; sdk = mini; host = "linux";
      compiler = baselineCompiler; linker = baselineLinker; }];
  };
  matrixPlan = resolve "focused" matrixExample;
  projectSelection = {
    name = "project-toolchains"; hypothesis = "Independent SDK, compiler and linker selection without version exclusions";
    components = base: {
      linkers.no-project-driver-interface = builtins.removeAttrs base.linkers.${baselineLinker} [ "clangLinkInterface" ];
    };
    applications = [{
      apps = [ "isim-pods" ]; targets = [ "simulator" ]; sdks = [ "isim" "scalino-ios" zigSDK ]; hosts = [ "linux" ];
      compilers = map clang comparisonVersions;
      linkers = map lld comparisonVersions ++ [ ("llvm" + baseline + "-pristine") ];
    }];
    # The pinned iSim project builder only produces x86-64 simulator code.
    cases = [
      { app = "isim-pods"; target = "simulator-arm64"; sdk = "scalino-ios"; host = "linux";
        compiler = baselineCompiler; linker = baselineLinker; }
      { app = "isim-pods"; target = "simulator"; sdk = "scalino-ios"; host = "linux";
        compiler = baselineCompiler; linker = "mold"; }
      { app = "isim-pods"; target = "simulator"; sdk = "scalino-ios"; host = "linux";
        compiler = baselineCompiler; linker = "no-project-driver-interface"; }
    ];
  };
  projectToolchains = resolve "focused" projectSelection;
  suiteSelection = {
    name = "suite-toolchains"; hypothesis = "CMake suites share application eligibility and reference selection";
    applications = [{
      apps = [ "llvm-float" ]; targets = [ "device" ]; sdks = [ "isim" "scalino-ios" ]; hosts = [ "linux" ];
      compilers = map clang comparisonVersions ++ [ "tinycc" ]; linkers = [ baselineLinker ];
    } {
      apps = [ "llvm-float" ]; targets = [ "device" ]; sdks = [ "apple" ]; hosts = [ "macos" ];
      compilers = [ "apple-clang" ]; linkers = [ "apple-modern" ];
    }];
  };
  suitePlan = resolve "focused" suiteSelection;
  invalidReferenceSelection = {
    name = "invalid-reference"; hypothesis = "Candidates sharing an incompatible Apple baseline remain excluded";
    components = base: {
      linkers.invalid-baseline = base.linkers.mold // { baseline = "mold"; };
      linkers.open-baseline = base.linkers.mold // { baseline = baselineLinker; };
      linkers.self-baseline = base.linkers.${baselineLinker} // { baseline = "self-baseline"; };
    };
    applications = [{
      apps = [ "minimal" ]; targets = [ "device" ]; hosts = [ "linux" ];
      sdks = [ mini "scalino-ios" ]; compilers = [ baselineCompiler ];
      linkers = [ "invalid-baseline" "open-baseline" "self-baseline" baselineLinker ];
    }];
  };
  invalidReferencePlan = resolve "focused" invalidReferenceSelection;
  nativeSelection = {
    name = "native-only"; hypothesis = "Apple references do not prepare Linux dependencies";
    cases = [{ app = "minimal"; target = "device"; sdk = "apple"; host = "macos"; compiler = "apple-clang"; linker = "apple-modern"; }];
  };
  nativeOnly = resolve "focused" nativeSelection;
  discoverySelection = {
    name = "native-discovery"; hypothesis = "lit discovers tests outside the former directory allowlist";
    regressions = [{ llvm = regressionVersion; compiler = clang regressionVersion;
      project = "clang"; directory = "Sema"; tests = null; }];
  };
  nativeDiscovery = resolve "focused" discoverySelection;
  overlappingLit = {
    name = "overlapping-lit"; hypothesis = "A shared suite is measured once with the union of selections";
    regressions = map (tests: {
      llvm = regressionVersion; project = "llvm"; directory = "MC/MachO"; inherit tests;
    }) [ [ "a.s" "b.s" ] [ "b.s" "c.s" ] ];
  };
  classicSelection = {
    name = "classic-toolchains"; hypothesis = "The same native tests can select distinct compiler versions";
    regressions = builtins.concatMap (linker:
      map (compiler: { inherit compiler linker; })
        (map clang (comparisonVersions ++ [ baseline ])))
      [ "cctools" baselineLinker ];
  };
  classicPlan = resolve "focused" classicSelection;
  mergedLit = resolve "focused" overlappingLit;
  discoveryUnion = overlappingLit // {
    regressions = overlappingLit.regressions ++ [{ llvm = regressionVersion; project = "llvm"; directory = "MC/MachO"; tests = null; }];
  };
  discoveredLit = resolve "focused" discoveryUnion;
  # Reuse the exact focused plans already checked above.
  focusedPlan = scenario: (builtins.head (builtins.filter
    (e: e.plan.selected == [ scenario ]) focusedPlans)).plan;
  # These selections intentionally have no eligibility restriction other than
  # the declared SDK targets. Exact coverage is checked by validate.
  targetOnly = p:
    let sdks = import ../sdks.nix;
        supported = c: builtins.elem c.target sdks.${c.sdk}.targets;
    in p.excluded != []
      && builtins.all (c: c.reasons == [ "unsupported-target" ] && !(supported c)) p.excluded
      && builtins.all supported (builtins.filter (c: c ? ref) p.cases);
in
assert builtins.all validate plans;
# Combining scenarios must preserve every selected and excluded identity,
# regardless of the component family or the number of overlapping selections.
assert builtins.all (field:
  let ids = rows: lib.uniqueStrings (map (c: c.id) rows);
  in ids combined.plan.${field} == ids (builtins.concatMap (e: e.plan.${field}) focusedPlans)
) [ "cases" "excluded" "relinks" ];
# Shared-object groups retain their boundaries across scenarios. Their union
# must not add cross-group pairs or schedule a pair twice.
assert let
  expected = lib.uniqueStrings (map builtins.toJSON
    (builtins.concatMap (e: e.plan.relinkPairs) focusedPlans));
  actual = lib.sort builtins.lessThan (map builtins.toJSON combined.plan.relinkPairs);
in actual == expected;
assert builtins.deepSeq registryChecks true;
# Hestia deduplicates native derivation paths, not package attribute names.
# Identical source/patch inputs must not be split into target-named derivations.
assert let
  packages = basePackages;
  sdks = baseRegistry.sdks;
  shared = lib.filterAttrs (_: d:
    builtins.elem "linux" d.hosts && !(d ? assets) && !(d.assembly ? triples) && !(d.assembly ? builds)) sdks;
in builtins.all (sdk:
  let paths = map (target: packages.${"sdk-" + sdk + "-" + target}.drvPath)
    shared.${sdk}.targets;
  in builtins.length (lib.unique paths) == 1
) (builtins.attrNames shared);
# Shared exact-selection coverage checks every requested toolchain combination.
# The native-layout example must include direct fresh contrasts between
# the patched baseline and each native-argument variant for every release.
assert let
  rows = builtins.filter (c: c.host == "linux") sample.cases;
  expected = lib.sort builtins.lessThan (builtins.concatMap (version:
    builtins.concatMap (target: lib.mapCartesianProduct builtins.toJSON {
      app = [ "minimal" "handmade" ]; target = [ target ]; compiler = [ (clang version) ];
      sdk = [ "scalino-ios" ];
      linker = [ ("llvm" + version) ] ++ map (kind:
        "llvm" + version + "-native-" + kind + "-" + target) [ "header" "stubs" "layout" ];
    }) baseRegistry.sdks.scalino-ios.targets
  ) (builtins.attrNames llvmReleases));
  actual = lib.sort builtins.lessThan (map (c:
    builtins.toJSON { inherit (c) app target compiler sdk linker; }) rows);
  pairs = allPairs rows (a: b: a.app == b.app && a.target == b.target
    && a.compiler == b.compiler && a.linker != b.linker);
in sample.excluded == [] && actual == expected
  && pairKeys sample.isolationPairs == pairKeys (map (pair: pair // { changed = [ "linker" ]; }) pairs);
assert validate { experiment = projectSelection; plan = projectToolchains; };
assert lib.sort builtins.lessThan (map (c: builtins.concatStringsSep "," c.reasons) projectToolchains.excluded)
  == [ "unsupported-compiler-driver-linker-interface" "unsupported-fixture-linker" "unsupported-fixture-target" ];
assert validate { experiment = suiteSelection; plan = suitePlan; };
# Reference coverage requires the same pinned source and native suite
# selection, not merely the right application and target identifiers.
assert let
  reference = builtins.head (builtins.filter (c: c.id == c.ref) suitePlan.cases);
  wrong = change: suitePlan // { cases = map (c: if c.id == reference.id
    then c // change else c) suitePlan.cases; };
  check = change: !(applicationCoverage { experiment = suiteSelection; plan = wrong change; } baseRegistry);
in check { flags = reference.flags ++ [ "-g" ]; }
  && check { directories = reference.directories ++ [ "wrong-directory" ]; }
  && check { source = reference.source // { uri = "github:wrong/source"; }; };
# Exact identities alone cannot detect a missing fixture, added product,
# changed SDK recipe or wrong direct-build metadata on a resolved case.
assert let
  p = matrixPlan;
  candidate = builtins.head (builtins.filter (c: c.host == "linux") p.cases);
  check = transform: !(applicationCoverage {
    experiment = matrixExample;
    plan = p // { cases = map (c: if c.id == candidate.id then transform c else c) p.cases; };
  } baseRegistry);
in check (c: builtins.removeAttrs c [ "appDefinition" ])
  && check (c: c // { products = c.products ++ [ "unexpected" ]; })
  && check (c: c // { products = c.products ++ [ "main.o" ]; })
  && check (c: c // { sdkDefinition = c.sdkDefinition // { targets = []; }; })
  && check (c: c // { profile = c.profile // { sdkVersion = "0.0"; }; });
# The shared coverage check verifies exact requested identities. Check the
# fixture's eligibility independently, rather than its current matrix size.
assert let
  registry = import ./registry.nix { experiment = suiteSelection; };
  supported = c: builtins.elem c.target registry.sdks.${c.sdk}.targets
    && builtins.elem registry.compilers.${c.compiler}.executable registry.apps.${c.app}.compilerExecutables;
in builtins.all supported suitePlan.cases
  && builtins.all (c: !(supported c)) suitePlan.excluded
  && builtins.any (c: c.reasons == [ "unsupported-target" ]) suitePlan.excluded
  && builtins.any (c: builtins.elem "unsupported-fixture-compiler" c.reasons) suitePlan.excluded;
assert validate { experiment = matrixExample; plan = matrixPlan; };
# An unchanged case inventory can still point a candidate at the wrong
# independently built native reference. Exercise the coverage oracle itself.
assert let
  candidate = builtins.head (builtins.filter (c: c.host == "linux" && c.target == "device") matrixPlan.cases);
  other = builtins.head (builtins.filter (c: c.id == c.ref && c.target == "simulator") matrixPlan.cases);
  incorrect = matrixPlan // { cases = map (c: if c.id == candidate.id
    then c // { ref = other.id; } else c) matrixPlan.cases; };
in !(applicationCoverage { experiment = matrixExample; plan = incorrect; } baseRegistry);
assert validate { experiment = nativeSelection; plan = nativeOnly; };
assert validate { experiment = invalidReferenceSelection; plan = invalidReferencePlan; };
assert builtins.length invalidReferencePlan.excluded == 6;
assert builtins.all (c:
  c.reasons == (if c.linker == "invalid-baseline" then [ "reference-unsupported-linker-host" ]
    else [ "reference-non-native-linker" ])) invalidReferencePlan.excluded;
assert builtins.length (builtins.filter (c: c.host == "macos") invalidReferencePlan.cases) == 1;
assert builtins.all (c: c.linker == baselineLinker || c.linker == "apple-modern") invalidReferencePlan.cases;
# Generic regressionCoverage checks exact identities, union and discovery precedence.
assert validate { experiment = discoverySelection; plan = nativeDiscovery; };
assert validate { experiment = classicSelection; plan = classicPlan; };
assert lib.uniqueStrings (map (c: c.linker) classicPlan.cases)
  == lib.uniqueStrings [ "cctools" baselineLinker ];
# A standalone linker is not a drop-in LD executable.
assert !(builtins.tryEval (builtins.deepSeq (resolve "focused" {
  name = "unsupported-ld64-interface"; hypothesis = "Native LD accepts direct Darwin arguments";
  regressions = [{ compiler = baselineCompiler;
    linker = builtins.head (builtins.attrNames (lib.filterAttrs (_: d:
      builtins.elem "linux" d.hosts && !(d ? clangLinkInterface))
      baseRegistry.linkers)); }];
}) true)).success;
assert validate { experiment = overlappingLit; plan = mergedLit; };
assert validate { experiment = discoveryUnion; plan = discoveredLit; };
# Native test-source and Makefile inventories must remain exact even when
# the requested compiler/linker and directory identities are unchanged.
assert let
  check = experiment: p: transform: let
    first = builtins.head p.cases;
  in !(regressionCoverage {
    inherit experiment;
    plan = p // { cases = map (c: if c.id == first.id then transform c else c) p.cases; };
  } baseRegistry);
in check discoverySelection nativeDiscovery (c: c // { source = c.source // { sourceKey = "wrong"; }; })
  && check discoverySelection nativeDiscovery (c: c // { source = c.source // { uri = "github:wrong/source"; }; })
  && check classicSelection classicPlan (c: c // { tests = builtins.tail c.tests; })
  && check classicSelection classicPlan (c: c // { target = "arm64-apple-macos11.0"; })
  && check classicSelection classicPlan (c: c // { source = c.source // { release = "wrong"; }; });
# All registered releases accept native discovery for every upstream project.
assert let
  suite = import ./lit-suite.nix;
  selection = {
    name = "all-compiler-sites";
    hypothesis = "Native compiler regression site selection is release-independent";
    regressions = builtins.concatMap (llvm: [
      { inherit llvm; project = "llvm"; directory = "MC/MachO"; tests = null; }
      { inherit llvm; compiler = clang llvm; project = "clang"; directory = "CodeGenObjC"; tests = null; }
    ]) suite.versions;
  };
  p = resolve "focused" selection;
in validate { experiment = selection; plan = p; };
# The common test source is the newest eligible pinned source, independent
# of any particular compiler or linker under test.
assert let
  suite = import ./lit-suite.nix;
  sources = import ./sources.nix;
  selected = (focusedPlan "macho-cross-discovery").cases;
in builtins.elem suite.commonVersion suite.versions
  && builtins.all (v: builtins.compareVersions
    sources.llvmReleases.${suite.commonVersion} sources.llvmReleases.${v} >= 0) suite.versions
  && selected != []
  && builtins.all (c: c.source == suite.matching.${suite.commonVersion}
    && c.tests == null) selected;
# Matching tests require a source pin; cross-version discovery still covers every LLD.
assert let
  suite = import ./lit-suite.nix;
  linkers = baseRegistry.linkers;
  lld = lib.filterAttrs (_: d: d.executable == "ld64.lld" && builtins.elem "linux" d.hosts) linkers;
  matching = lib.filterAttrs (_: d: d ? version && d ? release
    && builtins.hasAttr d.version suite.matching
    && suite.matching.${d.version}.release == "llvmorg-" + d.release) lld;
  selected = scenario: lib.uniqueStrings (map (c: c.linker) (focusedPlan scenario).cases);
in selected "macho-discovery" == builtins.attrNames matching
  && selected "macho-cross-discovery" == builtins.attrNames lld;
# The test source pin is independent of the linker's release label.
# Use the same real locked LLD package with its major-version label removed.
assert let
  e = {
    name = "independent-lit-linker"; hypothesis = "The native driver alias is sufficient for cross-source tests";
    components = base: {
      linkers.unversioned-lld = builtins.removeAttrs base.linkers.${baselineLinker} [ "version" ];
    };
    regressions = [{
      llvm = regressionVersion; project = "lld"; directory = "MachO";
      tests = null; linker = "unversioned-lld";
    }];
  };
  p = resolve "focused" e;
in validate { experiment = e; plan = p; }
  && p.excluded == [] && builtins.length p.cases == 1
  && builtins.all (c: c.source == (import ./lit-suite.nix).matching.${regressionVersion}
    && c.linkerDefinition.release == llvmReleases.${baseline}
    && !(c.linkerDefinition ? version)) p.cases
  && builtins.elem "unversioned-lld" p.dependencies;
assert targetOnly matrixPlan;
# A suite fixture declares its upstream inputs and driver capability, not a selected toolchain.
# Validate directory selections against the original locked source, not just
# against another copy of the catalog. This does not execute native discovery.
assert builtins.all (d: builtins.attrNames d == [ "compilerExecutables" "directories" "flags" "kind" "sourceKey" ]
  && d.compilerExecutables == [ "clang" ]
  && d.directories != []
  && builtins.length d.directories == builtins.length (lib.uniqueStrings d.directories)
  && builtins.all (directory:
    builtins.pathExists "${inputs.${d.sourceKey}.outPath}/${directory}/CMakeLists.txt")
    d.directories)
  (builtins.attrValues (import ./compiler-suites.nix));
# Check original direct inputs and project containers in the pinned trees.
# Xcode may generate schemes itself; a checked-in scheme is not required.
assert builtins.all (d: let
  exists = path: builtins.pathExists "${inputs.${d.sourceKey}.outPath}/${path}";
in if d.kind == "direct" then
  builtins.all exists ([ d.file ]
    ++ lib.optional (d ? plist) d.plist
    ++ lib.optional (d ? plistTool) d.plistTool
    ++ lib.optional (d ? embedDir) d.embedDir
    ++ map (resource: resource.source) (d.resources or []))
else if d.kind == "xcode-project" then
  let container = d.directory + "/" + d.container; in
  if lib.hasSuffix ".xcworkspace" d.container then exists (container + "/contents.xcworkspacedata")
  else lib.hasSuffix ".xcodeproj" d.container && exists (container + "/project.pbxproj")
else true) (builtins.attrValues (lib.filterAttrs (_: d: d ? sourceKey) baseRegistry.apps));
assert let
  linkers = baseRegistry.linkers;
  versions = builtins.attrNames (import ./sources.nix).llvmReleases;
  first = linkers."llvm${builtins.head versions}";
  unpatched = d: d // { patches = []; upstreamPatches = []; };
in builtins.all (version: let
  patched = linkers."llvm${version}";
  upstream = unpatched patched;
in patched.patches == first.patches && patched.patches != []
  && (patched.packagingPatches or true)
  && linkers."llvm${version}-upstream" == upstream
  && linkers."llvm${version}-pristine" == (upstream // { packagingPatches = false; })
) versions
  && linkers.mold-upstream == unpatched linkers.mold
  && linkers.mold-main-upstream == (unpatched linkers.mold // { sourceKey = "mold-main"; executable = "ld64.mold"; });
assert let
  linkers = baseRegistry.linkers;
  diagnostic = linkers.mold-apple-metadata-compat;
  p = focusedPlan "mold-metadata-compatibility";
  candidates = builtins.filter (c: c.host == "linux") p.cases;
in diagnostic.patches == linkers.mold.patches ++ [ (builtins.elemAt diagnostic.patches (builtins.length linkers.mold.patches)) ]
  && (builtins.elemAt diagnostic.patches (builtins.length linkers.mold.patches)).path == "patches/mold-apple-metadata-compat.patch"
  && diagnostic.emulatedToolIdentity == { tool = 3; version = 80609536; }
  && p.excluded == []
  && lib.uniqueStrings (map (c: c.sdk) candidates) == [ "minidarwin-21" "minidarwin-21-aligned" "minidarwin-21-retargeted" ]
  && builtins.all (c: c.sdk == "minidarwin-21" || c.linker == "mold-apple-metadata-compat") candidates
  && builtins.all (c: !(c.sdkDefinition ? stubPreparation)) (builtins.filter (c: c ? sdk) (focusedPlan "sdk-comparison").cases)
  && lib.uniqueStrings (map (c: c.linker) candidates) == [ "mold" "mold-apple-metadata-compat" ]
  && builtins.all (c: c.app == "handmade" && c.compilerDefinition.release == llvmReleases."22"
    && c.ref == "handmade-${c.target}-apple-apple-clang-apple-modern-macos") candidates
  && builtins.all (c: c.linker != "mold-apple-metadata-compat") (focusedPlan "alternative-linkers").cases;
assert let
  p = focusedPlan "component-isolation";
  byId = builtins.listToAttrs (map (c: { name = c.id; value = c; }) p.cases);
  kinds = lib.uniqueStrings (map (pair: builtins.concatStringsSep "+" pair.changed) p.isolationPairs);
  sdks = baseRegistry.sdks;
  expectedTargets = {
    ${mini} = sdks.${mini}.targets;
    isim = sdks.isim.targets;
    apple = sdks.${mini}.targets ++ sdks.isim.targets;
  };
in p.excluded == [] && kinds == [ "compiler" "host" "host+sdk" "linker" "sdk" ]
  && lib.uniqueStrings (map (c: c.sdk) p.cases) == builtins.attrNames expectedTargets
  && builtins.all (sdk:
    lib.uniqueStrings (map (c: c.target) (builtins.filter (c: c.sdk == sdk) p.cases))
      == lib.uniqueStrings expectedTargets.${sdk}) (builtins.attrNames expectedTargets)
  && builtins.all (c: !(c.sdkDefinition ? stubPreparation)) p.cases
  && lib.uniqueStrings (map (c: c.compilerDefinition.version)
    (builtins.filter (c: c.host == "macos" && c.compilerDefinition ? version) p.cases))
    == builtins.attrNames llvmReleases
  && builtins.all (pair: let a = byId.${pair.left}; b = byId.${pair.right}; in
    !(builtins.elem "host" pair.changed) || (a.compiler == b.compiler && a.linker == b.linker)
  ) p.isolationPairs
  && builtins.all (pair: byId.${pair.left}.app == byId.${pair.right}.app
    && byId.${pair.left}.target == byId.${pair.right}.target) p.isolationPairs
  && builtins.all (entry: entry.plan.isolationPairs == []) (builtins.filter (entry: entry.plan.scope != "focused") plans);
# Stub preparation is a deliberate controlled input change, not a new
# SDK or an emulated linker. Compare every stage of preparation on each
# host, and link the same verified object against each stage on Linux.
assert let
  p = focusedPlan "sdk-stub-differences";
  registry = baseRegistry;
  sdks = [ "minidarwin-21" "minidarwin-21-retargeted" "minidarwin-21-aligned" ];
  targets = registry.sdks."minidarwin-21".targets;
  public = builtins.filter (c: c.sdk != "apple") p.cases;
  byId = builtins.listToAttrs (map (c: { name = c.id; value = c; }) p.cases);
  keys = rows: lib.sort builtins.lessThan (map builtins.toJSON rows);
  expected = lib.mapCartesianProduct (c: c) {
    inherit sdks targets; host = [ "linux" "macos" ];
  };
  actual = map (c: { sdks = c.sdk; targets = c.target; inherit (c) host; }) public;
  pairs = builtins.concatMap (target: let
    rows = builtins.filter (c: c.target == target && c.host == "linux") public;
    ref = byId.${(builtins.head rows).ref};
    in allPairs (rows ++ [ ref ]) (_: _: true)) targets;
  controls = builtins.filter (pair: pair.changed == [ "sdk" ] || pair.changed == [ "host" ]) p.isolationPairs;
  expectedControls = map (pair: pair // {
    changed = if byId.${pair.left}.host == byId.${pair.right}.host then [ "sdk" ] else [ "host" ];
  }) (allPairs public (a: b: a.target == b.target
    && ((a.host == b.host && a.sdk != b.sdk) || (a.sdk == b.sdk && a.host != b.host))));
in p.excluded == [] && keys actual == keys expected
  && builtins.all (c: c.compiler == baselineCompiler && c.linker == baselineLinker
    && c.app == "handmade") public
  && pairKeys controls == pairKeys expectedControls
  && pairKeys p.relinkPairs == pairKeys pairs;
# Exercise several fixtures, targets and profiles in one selection. Compare
# the indexed control pairing with the independent exhaustive definition.
assert let
  e = {
    name = "multi-fixture-controls";
    hypothesis = "Grouping must preserve exact compatible pairs";
    isolation = [{
      apps = [ "minimal" "handmade" ]; targets = [ "device" "simulator" "simulator-arm64" ];
      hosts = [ "linux" ]; sdks = [ "scalino-ios" ];
      compilers = [ baselineCompiler ]; linkers = [ baselineLinker "cctools" ];
    }];
    sharedObjects = e.isolation;
  };
  p = resolve "focused" e;
  rows = p.cases;
  compatible = a: b: a.app == b.app && a.target == b.target;
  byId = builtins.listToAttrs (map (c: { name = c.id; value = c; }) rows);
  changed = a: b: builtins.filter (k: a.${k} != b.${k}) [ "compiler" "host" "linker" "sdk" ];
  expectedIsolation = map (pair: pair // {
    changed = changed byId.${pair.left} byId.${pair.right};
  }) (allPairs rows (a: b: let diff = changed a b; in compatible a b && (a.profile or null) == (b.profile or null)
    && (builtins.length diff == 1 || diff == [ "host" "sdk" ])));
  expectedRelinks = allPairs rows (a: b: compatible a b && a.source == b.source);
in validate { experiment = e; plan = p; }
  && p.excluded == [] && expectedIsolation != [] && expectedRelinks != []
  && pairKeys p.isolationPairs == pairKeys expectedIsolation
  && pairKeys p.relinkPairs == pairKeys expectedRelinks;
assert let
  check = scenario: sdk: moldLinker: versions: let
  p = focusedPlan scenario;
  byId = builtins.listToAttrs (map (c: { name = c.id; value = c; }) p.cases);
  candidates = builtins.filter (c: c.host == "linux") p.cases;
  references = builtins.filter (c: c.host == "macos") p.cases;
  # Each selected Mold variant and matched LLD share the Apple reference.
  # The same contract applies to ordinary and explicitly historical groups.
  ordered = a: b: if a.id < b.id then { left = a.id; right = b.id; }
    else { left = b.id; right = a.id; };
  expectedPairs = (map (c: ordered c byId.${c.ref}) candidates)
    ++ builtins.concatMap (c: map (d: ordered c d)
      (builtins.filter (d: d.target == c.target && d.compiler == c.compiler
        && d.linker == lld c.compilerDefinition.version) candidates))
      (builtins.filter (c: c.linker == moldLinker) candidates);
  pairKeys = pairs: lib.uniqueStrings (map builtins.toJSON pairs);
in p.excluded == [] && expectedPairs != []
  && lib.uniqueStrings (map (c: c.compilerDefinition.version)
    (builtins.filter (c: c.linker == moldLinker) candidates)) == versions
  && builtins.all (c: c.sdk == sdk && builtins.elem c.compilerDefinition.version versions
    && (c.linker == moldLinker || c.linker == lld c.compilerDefinition.version)) candidates
  && lib.uniqueStrings (map (c: c.target) candidates) == lib.uniqueStrings baseRegistry.sdks.${sdk}.targets
  && builtins.all (c: c.compiler == "apple-clang" && c.linker == "apple-modern") references
  && pairKeys p.relinkPairs == pairKeys expectedPairs
  && builtins.length p.relinkPairs == builtins.length expectedPairs
  ;
in check "shared-object-linking" mini "mold" (builtins.attrNames llvmReleases)
  && check "mold-metadata-relink" "minidarwin-21-aligned" "mold-apple-metadata-compat" [ "22" ];
# Hold source, compiler and public SDK constant for local/packaging patch
# comparisons; each group also includes its actual native Apple reference.
assert let
  p = focusedPlan "llvm-patch-differences";
  registry = baseRegistry;
  candidates = builtins.filter (c: c.host == "linux") p.cases;
  references = builtins.filter (c: c.host == "macos") p.cases;
  byId = builtins.listToAttrs (map (c: { name = c.id; value = c; }) p.cases);
  groups = builtins.groupBy (c: builtins.toJSON [ c.sdk c.target ]) candidates;
  expected = builtins.concatMap (sdk: map (target: builtins.toJSON [ sdk target ])
    registry.sdks.${sdk}.targets) [ mini "scalino-ios" ];
  pairs = builtins.concatMap (rows:
    allPairs (rows ++ [ byId.${(builtins.head rows).ref} ]) (_: _: true)
  ) (builtins.attrValues groups);
in p.excluded == [] && builtins.attrNames groups == lib.uniqueStrings expected
  && builtins.all (rows: builtins.length rows == 3
    && lib.uniqueStrings (map (c: c.linker) rows) == lib.uniqueStrings
      [ (builtins.replaceStrings [ "-upstream" ] [ "" ] baselineLinker)
        baselineLinker (builtins.replaceStrings [ "-upstream" ] [ "-pristine" ] baselineLinker) ]
    && builtins.length (lib.uniqueStrings (map (c: c.ref) rows)) == 1
    && builtins.all (c: c.compiler == baselineCompiler && c.app == "handmade") rows
  ) (builtins.attrValues groups)
  && builtins.all (c: c.linker == "apple-modern" && c.compiler == "apple-clang") references
  && pairKeys p.relinkPairs == pairKeys pairs;
assert builtins.all (entry: entry.plan.relinks == [] && entry.plan.relinkLinux.include == []
    && entry.plan.relinkMacos.include == []) (builtins.filter (entry: entry.plan.scope != "focused") plans);
# The same group declarations work without a named scenario.
assert let
  e = { name = "direct-control-groups"; hypothesis = "No named scenario dispatch";
    inherit (scenarios.component-isolation) isolation;
    inherit (scenarios.shared-object-linking) sharedObjects;
  };
  p = resolve "focused" e;
  named = resolve "focused" { name = "named-controls"; hypothesis = e.hypothesis;
    scenarios = [ "component-isolation" "shared-object-linking" ]; };
in validate { experiment = e; plan = p; }
  && p.cases == named.cases && p.isolationPairs == named.isolationPairs
  && p.relinks == named.relinks;
# An excluded group must not borrow references from unrelated ordinary
# application requests, even when their reference IDs already exist.
assert let
  invalid = {
    apps = [ "handmade" ]; targets = [ "simulator" ]; sdks = [ "apple" ]; hosts = [ "linux" ];
    compilers = [ baselineCompiler ]; linkers = [ baselineLinker "cctools" ];
  };
  e = {
    name = "excluded-controls"; hypothesis = "Only eligible requests contribute control references";
    applications = [{
      apps = [ "handmade" ]; targets = [ "simulator" ]; sdks = [ "apple" ]; hosts = [ "macos" ];
      compilers = [ "apple-clang" ]; linkers = [ "apple-modern" "apple-classic" ];
    }];
    isolation = [ invalid ];
    sharedObjects = [ invalid ];
  };
  p = resolve "focused" e;
in validate { experiment = e; plan = p; }
  && builtins.length p.cases == 2
  && builtins.length p.excluded == 2
  && builtins.all (c: c.reasons == [ "unsupported-sdk-host" ]) p.excluded
  && p.isolationPairs == [] && p.relinkPairs == [] && p.relinks == []
  && p.relinkLinux.include == [] && p.relinkMacos.include == [];
# Native linker controls cover each fixture and target using both installed
# Apple implementations. Neither reference borrows another build or SDK.
assert let
  p = focusedPlan "apple-linker-controls";
  apps = [ "minimal" "handmade" "minimal-c" "bazel-minimal" "handmade-uikit" ];
  expected = lib.sort builtins.lessThan (lib.mapCartesianProduct (c: builtins.toJSON c) {
    app = apps; target = baseRegistry.sdks.apple.targets;
    linker = [ "apple-classic" "apple-modern" ];
  });
  actual = lib.sort builtins.lessThan (map (c:
    builtins.toJSON { inherit (c) app target linker; }) p.cases);
  pairs = allPairs p.cases (a: b: a.app == b.app && a.target == b.target && a.linker != b.linker);
in p.excluded == [] && actual == expected
  && builtins.all (c: c.host == "macos" && c.sdk == "apple"
    && c.compiler == "apple-clang" && c.id == c.ref
    && !(c.linkerDefinition ? baseline)) p.cases
  && pairKeys p.isolationPairs == pairKeys (map (pair: pair // { changed = [ "linker" ]; }) pairs)
  && p.dependencies == [ "verify-tools" ] && p.linux.include == [] && p.relinks == [];
# Relinking is not restricted to a Linux origin or destination.
assert let
  e = { name = "native-relinks"; hypothesis = "The same selection works for two native linkers";
    sharedObjects = [{
      apps = [ "handmade" ]; targets = [ "simulator" ]; sdks = [ "apple" ]; hosts = [ "macos" ];
      compilers = [ "apple-clang" ]; linkers = [ "apple-modern" "apple-classic" ];
    }];
  };
  p = resolve "focused" e;
in validate { experiment = e; plan = p; }
  && builtins.length p.relinkPairs == 1 && builtins.length p.relinks == 2
  && p.relinkLinux.include == [] && p.relinkMacos.include != [];
assert let
  p = focusedPlan "llvm-sdk-fixture";
  fixtures = builtins.filter (c: c.host == "linux") p.cases;
  versions = lib.uniqueStrings (map (c: c.compilerDefinition.version) fixtures);
in p.excluded == [] && versions == (import ./lit-suite.nix).versions
  && builtins.all (c: c.compilerDefinition.version == c.linkerDefinition.version
    && c.sdk == "llvm" + c.compilerDefinition.version + "-simulator-fixture") fixtures;
# Routine controls select the latest pinned original SDK, not an aligned
# historical variant or an unrelated Zig release without headers.
assert let
  sources = import ./sources.nix;
  sdks = baseRegistry.sdks;
  smoke = resolve "smoke" null;
  full = resolve "full" null;
  # Routine Apple references are generated by eligible candidates, not a
  # second scenario selection of the same app/target/baseline.
  generatedReferences = p: let
    candidates = builtins.filter (c: c ? ref && c.host == "linux") p.cases;
    references = builtins.filter (c: c ? ref && c.id == c.ref) p.cases;
  in lib.uniqueStrings (map (c: c.ref) candidates)
    == lib.uniqueStrings (map (c: c.id) references);
  linuxSDKs = p: lib.uniqueStrings (map (c: c.sdk)
    (builtins.filter (c: c.host == "linux" && c ? sdk) p.cases));
in generatedReferences smoke && generatedReferences full
  && lib.uniqueStrings (map (c: c.linker) (builtins.filter (c: c.host == "macos") smoke.cases)) == [ "apple-modern" ]
  && lib.uniqueStrings (map (c: c.linker) (builtins.filter (c: c.host == "macos") full.cases)) == [ "apple-classic" "apple-modern" ]
  && linuxSDKs smoke == [ mini ]
  && lib.uniqueStrings (map (c: c.target) smoke.cases) == lib.uniqueStrings sdks.${mini}.targets
  && builtins.elem zigSDK (linuxSDKs full)
  && sdks.${mini}.repo == sources.sdkReleases.minidarwin.repo
  && !(sdks.${mini} ? stubPreparation)
  && sdks.${zigSDK}.assembly.kind == "layout"
  && builtins.all (v: builtins.compareVersions
    (lib.removePrefix "minidarwin-" mini) v >= 0)
    (builtins.attrNames sources.sdkReleases.minidarwin.versions);
# One exact inventory oracle for SDK-target application sweeps, with
# independent fixture and tool identity assertions specific to each sweep.
assert let
  sources = import ./sources.nix;
  versions = builtins.attrNames llvmReleases;
  zigVersions = builtins.attrNames sources.zigReleases;
  sdkFamilies = [ mini "scalino-ios" ];
  public = builtins.attrNames (lib.filterAttrs (_: d:
    builtins.elem "linux" d.hosts && !(d ? stubPreparation)) baseRegistry.sdks);
  expected = sdk: apps: compilers: linkers: lib.mapCartesianProduct builtins.toJSON {
    sdk = [ sdk ]; app = apps; target = baseRegistry.sdks.${sdk}.targets;
    compiler = compilers; linker = linkers;
  };
  llvmRows = sdk: apps: version: expected sdk apps [ (clang version) ] [ (lld version) ];
  alternativeLinkers = lib.filterAttrs (_: d: builtins.elem "linux" d.hosts
    && d.executable != "ld64.lld" && !(d ? emulatedToolIdentity)) baseRegistry.linkers;
  directAlternatives = builtins.attrNames (lib.filterAttrs (_: d:
    (d.clangLinkInterface or null) == "darwin") alternativeLinkers);
  compilerIds = executables: builtins.attrNames (lib.filterAttrs (_: d:
    builtins.elem "linux" d.hosts && builtins.elem d.executable executables) baseRegistry.compilers);
  zig = compilerIds [ "zig" ];
  clangs = map clang versions;
  profiles = builtins.attrNames (import ../minimal-build-profiles.nix).handmadeOptimisations;
  check = scenario: requested: predicate: let
    p = focusedPlan scenario;
    rows = builtins.filter (c: c.host == "linux" && c ? ref) p.cases;
    actual = lib.sort builtins.lessThan (map (c:
      builtins.toJSON { inherit (c) app target compiler linker sdk; }) rows);
  in requested != [] && p.excluded == [] && actual == lib.uniqueStrings requested
    && builtins.all predicate rows;
  # Only alternatives with a direct Darwin interface receive the original
  # Makefile controls. Keep their independent native inventory exact.
  classicExpected = lib.mapCartesianProduct builtins.toJSON {
    linker = directAlternatives; compiler = clangs;
  };
  classicActual = lib.sort builtins.lessThan (map (c:
    builtins.toJSON { inherit (c) linker compiler; })
    (builtins.filter (c: (c.suite or "") == "classic-ld64")
      (focusedPlan "alternative-linkers").cases));
  suites = builtins.attrNames (import ./compiler-suites.nix);
  suiteInputs = c: c.flags == baseRegistry.apps.${c.app}.flags
    && c.source.inspectVersion == c.compilerDefinition.version;
  resources = builtins.attrNames (lib.filterAttrs (_: a: a.kind == "direct" && a ? resources) baseRegistry.apps);
in check "sdk-comparison" (builtins.concatMap (sdk:
    expected sdk [ "minimal" "handmade" ] [ baselineCompiler ] [ baselineLinker ]) public) (_: true)
  && check "framework-headers" (builtins.concatMap (sdk:
    expected sdk [ "handmade" "handmade-uikit" "bazel-minimal" ] [ baselineCompiler ] [ baselineLinker ]) public) (_: true)
  && check "zig-sdks" (builtins.concatMap (sdk:
    expected sdk [ "minimal" "handmade" ] [ baselineCompiler ] [ baselineLinker "cctools" ])
    (map sources.zigSDKName sources.zigSDKVersions)) (_: true)
  && check "alternative-linkers" (builtins.concatMap (sdk:
    expected sdk [ "minimal" "handmade" ] [ baselineCompiler ]
      (builtins.attrNames alternativeLinkers)) sdkFamilies) (_: true)
  && classicExpected != [] && classicActual == lib.sort builtins.lessThan classicExpected
  && check "zig-compilers" (builtins.concatMap (sdk:
    expected sdk [ "handmade" "zig-c" ] zig [ baselineLinker ]
    ++ expected sdk [ "zig-c" ] clangs [ baselineLinker ]) sdkFamilies) (_: true)
  && check "zig-embed" (builtins.concatMap (sdk:
    expected sdk [ "zig-c-embed" ] (clangs ++ zig) [ baselineLinker ]) sdkFamilies) (_: true)
  && check "optimisation" (builtins.concatMap (sdk:
    expected sdk profiles (compilerIds [ "clang" "zig" ]) [ baselineLinker ]) sdkFamilies) (_: true)
  && check "mold-comparison" (builtins.concatMap (sdk:
    expected sdk [ "minimal" "handmade" ] [ baselineCompiler ]
      [ "mold" "mold-upstream" "mold-main-upstream" ]) sdkFamilies) (_: true)
  && check "zig-native-toolchains" (builtins.concatMap (sdk:
    builtins.concatMap (version: expected sdk [ "minimal-c" "handmade" ]
      [ ("zig" + version + "-cc") ] [ ("zig" + version + "-native") baselineLinker ]) zigVersions
  ) sdkFamilies) (c: c.linker == baselineLinker
    || c.compilerDefinition.release == c.linkerDefinition.release)
  && check "framework-llvm-versions" (builtins.concatMap (sdk:
    builtins.concatMap (llvmRows sdk [ "bazel-minimal" "handmade-uikit" ]) versions
  ) sdkFamilies) (c: builtins.elem "payload.tar" c.products)
  && check "framework-linkers" (builtins.concatMap (sdk:
    expected sdk [ "bazel-minimal" "handmade-uikit" ] [ baselineCompiler ]
      ([ ("llvm" + baseline) baselineLinker ("llvm" + baseline + "-pristine") ] ++ directAlternatives)
  ) sdkFamilies) (c: builtins.elem "payload.tar" c.products)
  && check "llvm-test-suite" (
    builtins.concatMap (sdk: llvmRows sdk suites baseline) sdkFamilies
    ++ builtins.concatMap (llvmRows mini [ "llvm-float" ]) versions) (c: suiteInputs c
      && (c.app != "llvm-alac" || c.directories == [ "MultiSource/Applications/ALAC" ])
      && (c.app != "llvm-kimwitu" || c.directories == [ "MultiSource/Applications/kimwitu++" ])
      && (c.app != "llvm-hbd" || c.directories == [ "MultiSource/Applications/hbd" ])
      && (c.app != "llvm-siod" || c.directories == [ "MultiSource/Applications/siod" ])
      && (c.app != "llvm-dparser" || c.directories == [ "MultiSource/Applications/d" ])
      && (c.app != "llvm-jm" || c.directories == [ "MultiSource/Applications/JM" ]))
  && builtins.all (app: builtins.elem app suites) [ "llvm-alac" "llvm-kimwitu" "llvm-hbd" "llvm-siod" "llvm-dparser" "llvm-jm" ]
  && check "llvm-lto-versions" (builtins.concatMap
    (llvmRows mini [ "llvm-lto-off" "llvm-lto-thin" "llvm-lto-full" ]) versions) suiteInputs
  && check "bundle-resources" (builtins.concatMap (sdk:
    expected sdk resources [ baselineCompiler ] [ baselineLinker ]
  ) (sdkFamilies ++ [ "isim" ])) (c: builtins.elem "payload.tar" c.products);
# All original iSim projects receive their declared targets and selected
# toolchain in the correct named group, not merely somewhere in the union.
assert let
  apps = lib.filterAttrs (_: a:
    a.kind == "xcode-project" && (a.sourceKey or null) == "isim") baseRegistry.apps;
  groups = { isim-samples = "isim/samples/"; isim-fixtures = "isim/tests/fixtures/"; };
  check = scenario: selectedApps: sdks: let
    p = focusedPlan scenario;
    expected = lib.sort builtins.lessThan (builtins.concatMap (app:
      builtins.concatMap (sdk: map (target: builtins.toJSON {
        inherit app target sdk; compiler = baselineCompiler; linker = baselineLinker;
      }) (lib.intersectLists apps.${app}.targets baseRegistry.sdks.${sdk}.targets)) sdks
    ) (builtins.attrNames selectedApps));
    rows = builtins.filter (c: c.host == "linux") p.cases;
    actual = lib.sort builtins.lessThan (map (c:
      builtins.toJSON { inherit (c) app target sdk compiler linker; }) rows);
  in expected != [] && p.excluded == [] && actual == expected
    && builtins.all (c: c.products == [ "executable" "payload.tar" ]) rows;
in apps.isim-app-clip.directory == "isim/samples/HelloAppClip"
  && apps.isim-app-clip.container == "HelloAppClip.xcodeproj"
  && apps.isim-app-clip.scheme == "HelloAppClip"
  && apps.isim-app-clip.leaf == "HelloAppClip"
  && builtins.all (a: builtins.any (prefix: lib.hasPrefix prefix a.directory)
    (builtins.attrValues groups)) (builtins.attrValues apps)
  && builtins.all (scenario: check scenario
    (lib.filterAttrs (_: a: lib.hasPrefix groups.${scenario} a.directory) apps)
    [ "isim" ]) (builtins.attrNames groups)
  && check "isim-project-sdks" apps [ "isim" mini "scalino-ios" ];
# Alternative compiler controls cover both SDKs, with only the original
# x86 assembler architecture restriction.
assert let
  registry = baseRegistry;
  p = focusedPlan "alternative-compilers";
  rows = builtins.filter (c: c.host == "linux") p.cases;
  fixtures = { tcc = "handmade"; cproc-qbe = "minimal-c"; rsasm = "minimal";
    nasm = "minimal"; yasm = "minimal"; };
  compilers = lib.filterAttrs (_: d: builtins.elem "linux" d.hosts
    && builtins.hasAttr d.executable fixtures) registry.compilers;
  triples = (import ../minimal-build-profiles.nix).handmade.targets;
  expected = lib.sort builtins.lessThan (builtins.concatMap (sdk:
    builtins.concatMap (compiler:
      let executable = compilers.${compiler}.executable; in
      map (target: builtins.toJSON { inherit sdk compiler target; app = fixtures.${executable}; })
        (builtins.filter (target: !(builtins.elem executable [ "nasm" "yasm" ])
          || lib.hasPrefix "x86_64-" triples.${target}) registry.sdks.${sdk}.targets)
    ) (builtins.attrNames compilers)
  ) [ mini "scalino-ios" ]);
  actual = lib.sort builtins.lessThan (map (c:
    builtins.toJSON { inherit (c) sdk compiler target app; }) rows);
in p.excluded == [] && actual == expected
  && builtins.all (c: c.linker == baselineLinker) rows;
# Explicit requests and preset selection use the same native ISA eligibility.
assert let
  e = {
    name = "assembler-architectures";
    hypothesis = "Do not schedule x86 assemblers for ARM fixtures";
    applications = [{
      apps = [ "minimal" ]; sdks = [ "scalino-ios" ]; targets = [ "device" "simulator" "simulator-arm64" "unknown" ];
      hosts = [ "linux" ]; compilers = [ "nasm" "yasm" ]; linkers = [ baselineLinker ];
    }];
  };
  p = resolve "focused" e;
in validate { experiment = e; plan = p; }
  && builtins.length p.excluded == 6
  && builtins.all (c: c.target != "simulator" && c.reasons ==
    (if c.target == "unknown" then [ "unsupported-fixture-target" "unsupported-target" ]
     else [ "unsupported-compiler-architecture" ])) p.excluded
  && builtins.length p.cases == 3
  && builtins.all (c: c.target == "simulator") p.cases;
# Open CMake tools remain selected on macOS, and unsupported native
# project-toolchain combinations cannot silently become Apple builds.
assert let
  e = { name = "open-native-controls"; hypothesis = "Host does not select a compiler";
    isolation = [{
      apps = [ "llvm-float" ]; targets = [ "device" ]; hosts = [ "macos" ];
      sdks = [ "apple" mini ]; compilers = [ baselineCompiler ]; linkers = [ baselineLinker ];
    }];
    applications = [{
      apps = [ "isim-pods" ]; targets = [ "simulator" ]; hosts = [ "macos" ];
      sdks = [ "apple" ]; compilers = [ baselineCompiler ]; linkers = [ baselineLinker ];
    }];
  };
  p = resolve "focused" e;
  open = builtins.filter (c: c.compiler == baselineCompiler) p.cases;
in validate { experiment = e; plan = p; }
  && builtins.length open == 2
  && builtins.all (c: c.source.inspectVersion == baseline) open
  && builtins.any (pair: pair.changed == [ "sdk" ]) p.isolationPairs
  && map (c: c.reasons) p.excluded == [ [ "unsupported-native-project-toolchain" ] ];
# Public source-only SDK layouts and trees use exactly the same definitions
# on both hosts. Exercise the existing isolation path without multiplying
# routine experiment selections or claiming that these partial SDKs compile.
assert let
  fixture = "llvm" + regressionVersion + "-simulator-fixture";
  e = { name = "source-sdk-host-controls"; hypothesis = "Native Nix staging is independent of host";
    isolation = [{
      apps = [ "minimal" ]; targets = [ "simulator" ]; hosts = [ "linux" "macos" ];
      sdks = [ fixture "graphics-gd-macos" ];
      compilers = [ baselineCompiler ]; linkers = [ baselineLinker ];
    }];
  };
  p = resolve "focused" e;
  public = builtins.filter (c: c.sdk != "apple") p.cases;
  registry = import ./registry.nix { experiment = e; };
  macPackages = import ./packages.nix { inherit inputs registry; system = "aarch64-darwin"; };
in validate { experiment = e; plan = p; }
  && p.excluded == []
  && builtins.length public == 4
  && builtins.length (builtins.filter (pair: pair.changed == [ "host" ]) p.isolationPairs) == 2
  && builtins.all (c: builtins.hasAttr ("sdk-" + c.sdk + "-" + c.target) macPackages)
    (builtins.filter (c: c.host == "macos") public);
# A standalone linker command does not imply compatibility with the
# Clang-driven CMake route. Direct fixtures must remain selectable.
assert let
  registry = baseRegistry;
  standalone = builtins.attrNames (lib.filterAttrs (_: d:
    builtins.elem "linux" d.hosts && !(d ? clangLinkInterface)) registry.linkers);
  e = { name = "linker-interface-controls"; hypothesis = "Select actual native linker interfaces";
    applications = [{
      apps = [ "minimal" "llvm-float" ]; targets = [ "device" ]; hosts = [ "linux" ];
      sdks = [ mini ]; compilers = [ baselineCompiler ];
      linkers = standalone ++ [ baselineLinker ];
    }];
  };
  p = resolve "focused" e;
in validate { experiment = e; plan = p; }
  && standalone != []
  && lib.uniqueStrings (map (c: c.linker) p.excluded) == standalone
  && builtins.all (c: c.app == "llvm-float"
    && c.reasons == [ "unsupported-compiler-driver-linker-interface" ]) p.excluded
  && lib.uniqueStrings (map (c: c.linker)
    (builtins.filter (c: c.app == "minimal" && c.host == "linux") p.cases))
    == lib.uniqueStrings (standalone ++ [ baselineLinker ]);
# A compiler's version is not a declaration of its auxiliary tools.
# Both examples use the same actual pinned package; only the explicit
# companion-tool selection changes CMake eligibility and dependency closure.
assert let
  e = {
    name = "compiler-companion-controls";
    hypothesis = "Companion LLVM tools are independent of compiler version labels";
    components = base: {
      compilers.no-companions = builtins.removeAttrs base.compilers.${baselineCompiler} [ "llvmToolsVersion" ];
      compilers.explicit-companions = base.compilers.${baselineCompiler} // {
        llvmToolsVersion = builtins.head alternatives;
      };
    };
    applications = [{
      apps = [ "minimal" "llvm-float" ]; targets = [ "device" ]; hosts = [ "linux" ];
      sdks = [ mini ]; compilers = [ "no-companions" "explicit-companions" ]; linkers = [ baselineLinker ];
    }];
  };
  p = resolve "focused" e;
  rows = builtins.filter (c: c.host == "linux" && c.app == "llvm-float") p.cases;
in validate { experiment = e; plan = p; }
  && builtins.length rows == 1
  && builtins.all (c: c.compiler == "explicit-companions"
    && c.compilerDefinition.version == baseline
    && c.source.inspectVersion == builtins.head alternatives) rows
  && builtins.elem ("lit-llvm-" + builtins.head alternatives) p.dependencies
  && builtins.any (c: c.compiler == "no-companions" && c.app == "minimal") p.cases
  && map (c: c.reasons) p.excluded == [ [ "missing-compiler-llvm-tools" ] ];
# An extension can use the same packaged compiler without requesting
# fixture metadata flags. Native references remain unmodified.
assert let
  e = {
    name = "compiler-metadata-controls";
    hypothesis = "Metadata flags follow the actual compile template";
    components = base: {
      compilers.no-sdk-metadata = base.compilers.${baselineCompiler} // {
        compileSteps = map (argv: builtins.filter (arg: arg != "{metadataFlags}") argv)
          base.compilers.${baselineCompiler}.compileSteps;
      };
    };
    applications = [{
      apps = [ "handmade" ]; targets = [ "device" ]; hosts = [ "linux" ];
      sdks = [ mini ]; compilers = [ baselineCompiler "no-sdk-metadata" ]; linkers = [ baselineLinker ];
    }];
  };
  p = resolve "focused" e;
  expected = (import ../minimal-build-profiles.nix).handmade.metadataFlags;
in validate { experiment = e; plan = p; }
  && p.excluded == [] && builtins.length p.cases == 3 && expected != []
  && builtins.all (c: c.profile.metadataFlags ==
    (if c.compiler == baselineCompiler then expected else [])) p.cases;
# Every discovery scenario covers the pinned source catalog, independent
# of the filenames present at any one upstream revision.
assert let
  versions = (import ./lit-suite.nix).versions;
  check = scenario: project: directories:
    let rows = (focusedPlan scenario).cases;
        expected = lib.sort builtins.lessThan (builtins.concatMap (v: map (d:
          builtins.toJSON { llvm = v; inherit project; directory = d; }) directories) versions);
        actual = lib.sort builtins.lessThan (map (c:
          builtins.toJSON { llvm = c.source.inspectVersion; inherit (c) project directory; }) rows);
    in actual == expected && builtins.all (c: c.tests == null
      && (project != "clang" || c.compiler == clang c.source.inspectVersion)) rows;
in check "llvm-mc-versions" "llvm" [ "MC/MachO" ]
  && check "llvm-macho-inspection" "llvm" [ "tools/llvm-objdump/MachO" "tools/llvm-readobj/MachO" "tools/llvm-lipo" ]
  && check "llvm-codegen-versions" "llvm" [ "CodeGen/AArch64" "CodeGen/X86" ]
  && check "clang-regression-versions" "clang" [ "CodeGen" "CodeGenObjC" "Driver" ];
# Independent compiler versions share one native test-source revision.
assert let
  suite = import ./lit-suite.nix;
  rows = (focusedPlan "clang-cross-discovery").cases;
  # The matched scenario above independently checks the intended directories.
  # Both experiments must select the same inventory at the common source.
  matched = builtins.filter (c: c.source.inspectVersion == suite.commonVersion)
    (focusedPlan "clang-regression-versions").cases;
  directories = lib.uniqueStrings (map (c: c.directory) matched);
  expected = lib.sort builtins.lessThan (builtins.concatMap (version:
    map (directory: builtins.toJSON { compiler = clang version; inherit directory; })
      directories) (builtins.attrNames llvmReleases));
  actual = lib.sort builtins.lessThan (map (c:
    builtins.toJSON { inherit (c) compiler directory; }) rows);
in directories != [] && actual == expected
  && builtins.all (c: c.project == "clang" && c.tests == null
    && c.source == suite.matching.${suite.commonVersion}) rows;
# A focused fixture variant can reuse an original pinned source without a
# permanent catalog entry. It receives its own fresh Apple references.
assert let
  e = {
    name = "focused-fixture";
    hypothesis = "Use an experiment-local fixture with a pinned source and original build route";
    components = base: {
      apps.focused-c = base.apps.zig-c // { flags = [ "-O2" "-g0" ]; };
    };
    applications = [{
      apps = [ "focused-c" ]; sdks = [ mini ]; targets = [ "device" ];
      hosts = [ "linux" ]; compilers = [ baselineCompiler ]; linkers = [ baselineLinker ];
    }];
  };
  p = resolve "focused" e;
in validate { experiment = e; plan = p; }
  && p.excluded == [] && builtins.length p.cases == 2
  && builtins.all (c: c.app == "focused-c" && c.source.sourceKey == "zig-fixtures"
    && c.appDefinition.flags == [ "-O2" "-g0" ]) p.cases
  && !(builtins.hasAttr "focused-c" baseRegistry.apps);
assert excludedSample.cases == sample.cases;
assert builtins.length excludedSample.excluded == 1;
assert (builtins.head excludedSample.excluded).reasons == [ "unsupported-target" ];
{
  inherit registryChecks;
  scopes = map (entry: entry.plan.scope) plans;
}
