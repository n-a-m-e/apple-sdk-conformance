{ inputs, pkgs ? inputs.nixpkgs.legacyPackages.x86_64-linux }:
let
  inherit (pkgs) lib;
  targets = (import ../minimal-build-profiles.nix).handmade.targets;
  active = import ./experiment.nix;
  scopes = [ "smoke" "full" "experimental" ];
  example = import ../experiment.example.nix;
  resolve = scope: experiment: import ./plan.nix { inherit lib scope experiment; };
  scenarios = import ./scenarios.nix;
  focusedNames = lib.subtractLists scopes (builtins.attrNames scenarios);
  # Check the native request contract for every plan, not individual
  # scenario names or a second list of expected upstream tests.
  regressionCoverage = entry:
    let
      requests = builtins.concatMap (name: scenarios.${name}.regressions or []) entry.plan.selected
        ++ (if entry.experiment == null then [] else entry.experiment.regressions or []);
      cases = builtins.filter (c: !(c ? ref)) entry.plan.cases;
      matches = r: c:
        if r ? llvm then (c.suite or "") == "lit"
          && c.source.inspectVersion == r.llvm && c.project == r.project
          && c.directory == r.directory && (c.linker or null) == (r.linker or null)
        else (c.suite or "") == "classic-ld64" && c.compiler == r.compiler && c.linker == r.linker;
      ordered = xs: lib.sort builtins.lessThan (lib.unique xs);
    in builtins.all (r: builtins.any (matches r) cases) requests
      && builtins.all (c:
        let selected = builtins.filter (r: matches r c) requests; in
        selected != [] && (c.suite != "lit" ||
          (if builtins.any (r: r.tests == null) selected then c.tests == null
           else c.tests != null && ordered c.tests == ordered (builtins.concatMap (r: r.tests) selected)))
      ) cases;
  # Check exact application selections, not hand-maintained scenario counts.
  applicationCoverage = entry: registry:
    let
      select = c: { inherit (c) app target sdk compiler linker; };
      groups = builtins.concatMap (name: scenarios.${name}.applications or []) entry.plan.selected
        ++ (if entry.experiment == null then [] else entry.experiment.applications or []);
      requested = lib.unique (builtins.concatMap (g: lib.mapCartesianProduct (c: c) {
        app = g.apps; target = g.targets; sdk = g.sdks; compiler = g.compilers; linker = g.linkers;
      }) groups ++ (if entry.experiment == null then [] else entry.experiment.cases or []));
      cases = builtins.filter (c: c ? ref) entry.plan.cases;
      reference = c: select c // {
        sdk = "apple";
        compiler = registry.compilers.${c.compiler}.baseline;
        linker = registry.linkers.${c.linker}.baseline;
      };
      expected = lib.unique (requested ++ map reference
        (builtins.filter (c: builtins.elem (select c) requested) cases));
      actual = map select (cases ++ entry.plan.excluded);
    in builtins.length actual == builtins.length expected
      && builtins.all (c: builtins.elem c actual) expected;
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
      registry = import ./registry.nix { inherit (entry) experiment; };
      packages = import ./packages.nix { system = "x86_64-linux"; inherit pkgs inputs registry; };
      replicas = builtins.concatMap (host:
        map (r: r // { inherit host; }) p.${host}.include
      ) [ "linux" "macos" ];
    in
    builtins.deepSeq p true
    && regressionCoverage entry
    && applicationCoverage entry registry
    && p.counts.applications + p.counts.regressions == builtins.length p.cases
    && p.counts.excluded == builtins.length p.excluded
    && builtins.all (row: row.reasons != []) p.excluded
    && (p.cases ++ p.excluded) != []
    && builtins.all (name: builtins.hasAttr name packages) p.dependencies
    # The worker checks actual Linux package requests against the archived
    # dependency list. Here check package existence and host-level roots.
    && (builtins.elem "worker-tools" p.dependencies) == builtins.any (c: c.host == "linux") p.cases
    && builtins.elem "verify-tools" p.dependencies
    && (builtins.any (c: c.host == "linux") p.cases || p.dependencies == [ "verify-tools" ])
    && builtins.all (c: builtins.isAttrs c.source) p.cases
    && builtins.all (c: !(c ? appDefinition) || builtins.attrNames c.profile == [ "metadataFlags" "sdkVersion" ]) p.cases
    && builtins.all (c: let a = registry.apps.${c.app}; in
      c.appDefinition == (builtins.removeAttrs a [
        "sourceKey" "metadataFlags" "targets" "compilerExecutables" "linkerExecutables"
      ]
        // lib.optionalAttrs (a ? file) {
          file = builtins.replaceStrings [ "{arch}" ] [ (builtins.head (lib.splitString "-" c.triple)) ] a.file;
        })
      && c.profile.metadataFlags == lib.optionals (c.host == "linux") (a.metadataFlags or [])
      && builtins.elem a.kind [ "direct" "xcode-project" ]
      && builtins.elem "executable" c.products
      && (builtins.elem "main.o" c.products) == (a.kind == "direct")
      && (builtins.elem "payload.tar" c.products) == (a.kind == "xcode-project" || a ? plist))
      (builtins.filter (c: c ? appDefinition) p.cases)
    && builtins.all (c: builtins.elem c.host [ "linux" "macos" ]
      && (!(c ? sdk) || (c.host == registry.sdks.${c.sdk}.host
        && c.triple == targets.${c.target}))
      && (c ? sdk || c.host == "linux")) p.cases
    && builtins.all (c: (!(c ? compiler) || (c.compilerDefinition == registry.compilers.${c.compiler}
      && builtins.elem c.host c.compilerDefinition.hosts))
      && (!(c ? linker) || (c.linkerDefinition == registry.linkers.${c.linker}
      && builtins.elem c.host c.linkerDefinition.hosts))) p.cases
    && builtins.all (c: !(c ? compiler && c.source ? inspectVersion)
      || c.compilerDefinition.version == c.source.inspectVersion) p.cases
    && builtins.all (c: (c.suite or "") != "compiler-suite"
      || (c.source ? inspectVersion) == (c.host == "linux")) p.cases
    && builtins.length replicas == 2 * builtins.length p.shards
    && builtins.all (s:
      let rows = builtins.filter (r: r.shard == s.id) replicas; in
      lib.sort builtins.lessThan (map (r: r.replica) rows) == [ 1 2 ]
      && builtins.all (r: r.runner == s.runner
        && builtins.all (c: !(builtins.elem c.id s.caseIds) || c.host == r.host) p.cases) rows
    ) p.shards;
  registryChecks = import ./check-registry.nix;
  sample = resolve "focused" example;
  excludedSample = resolve "focused" (example // { cases = (example.cases or []) ++ [
    { app = "handmade"; sdk = "isim"; target = "device"; compiler = "llvm22-clang"; linker = "llvm22-upstream"; }
  ]; });
  matrixExample = {
    name = "matrix-example"; hypothesis = "Select explicit dimensions without enumerating cases";
    applications = [{
      apps = [ "handmade" ]; targets = [ "device" "simulator" ];
      sdks = [ "minidarwin-21" "isim" ]; compilers = [ "llvm21-clang" "llvm22-clang" ];
      linkers = [ "llvm22-upstream" ];
    }];
    # An overlapping exact case must not be measured twice.
    cases = [{ app = "handmade"; target = "device"; sdk = "minidarwin-21";
      compiler = "llvm22-clang"; linker = "llvm22-upstream"; }];
  };
  matrixPlan = resolve "focused" matrixExample;
  projectSelection = {
    name = "project-toolchains"; hypothesis = "Independent SDK, compiler and linker selection without version exclusions";
    applications = [{
      apps = [ "isim-pods" ]; targets = [ "simulator" ]; sdks = [ "isim" "scalino-ios" "zig-darwin-017" ];
      compilers = [ "llvm20-clang" "llvm21-clang" "llvm23-clang" ];
      linkers = [ "llvm20-upstream" "llvm21-upstream" "llvm23-pristine" ];
    }];
  };
  projectToolchains = resolve "focused" projectSelection;
  suiteSelection = {
    name = "suite-toolchains"; hypothesis = "CMake suites share application eligibility and reference selection";
    applications = [{
      apps = [ "llvm-float" ]; targets = [ "device" ]; sdks = [ "isim" "scalino-ios" ];
      compilers = [ "llvm22-clang" "llvm23-clang" "tinycc" ]; linkers = [ "llvm22-upstream" ];
    } {
      apps = [ "llvm-float" ]; targets = [ "device" ]; sdks = [ "apple" ];
      compilers = [ "apple-clang" ]; linkers = [ "apple-modern" ];
    }];
  };
  suitePlan = resolve "focused" suiteSelection;
  nativeSelection = {
    name = "native-only"; hypothesis = "Apple references do not prepare Linux dependencies";
    cases = [{ app = "minimal"; target = "device"; sdk = "apple"; compiler = "apple-clang"; linker = "apple-modern"; }];
  };
  nativeOnly = resolve "focused" nativeSelection;
  discoverySelection = {
    name = "native-discovery"; hypothesis = "lit discovers tests outside the former directory allowlist";
    regressions = [{ llvm = "22"; project = "clang"; directory = "Sema"; tests = null; }];
  };
  nativeDiscovery = resolve "focused" discoverySelection;
  overlappingLit = {
    name = "overlapping-lit"; hypothesis = "A shared suite is measured once with the union of selections";
    regressions = map (tests: {
      llvm = "22"; project = "llvm"; directory = "MC/MachO"; inherit tests;
    }) [ [ "a.s" "b.s" ] [ "b.s" "c.s" ] ];
  };
  classicSelection = {
    name = "classic-toolchains"; hypothesis = "The same native tests can select distinct compiler versions";
    regressions = map (compiler: { inherit compiler; linker = "cctools"; })
      [ "llvm21-clang" "llvm22-clang" ];
  };
  classicPlan = resolve "focused" classicSelection;
  mergedLit = resolve "focused" overlappingLit;
  discoveryUnion = overlappingLit // {
    regressions = overlappingLit.regressions ++ [{ llvm = "22"; project = "llvm"; directory = "MC/MachO"; tests = null; }];
  };
  discoveredLit = resolve "focused" discoveryUnion;
  # Reuse the exact focused plans already checked above.
  focusedPlan = scenario: (builtins.head (builtins.filter
    (e: e.plan.selected == [ scenario ]) focusedPlans)).plan;
  candidateCount = scenario: builtins.length (builtins.filter (c: c ? ref && c.host == "linux") (focusedPlan scenario).cases);
in
assert builtins.all validate plans;
# Combining scenarios must preserve every selected and excluded identity,
# regardless of the component family or the number of overlapping selections.
assert builtins.all (field:
  let ids = rows: lib.sort builtins.lessThan (lib.unique (map (c: c.id) rows));
  in ids combined.plan.${field} == ids (builtins.concatMap (e: e.plan.${field}) focusedPlans)
) [ "cases" "excluded" ];
assert builtins.deepSeq registryChecks true;
# Hestia deduplicates native derivation paths, not package attribute names.
# Identical source/patch inputs must not be split into target-named derivations.
assert let
  packages = import ./packages.nix {
    system = "x86_64-linux"; inherit inputs pkgs;
    registry = import ./registry.nix { experiment = null; };
  };
  sdks = (import ./registry.nix { experiment = null; }).sdks;
  shared = lib.filterAttrs (_: d:
    d.host == "linux" && !(d ? assets) && !(d.assembly ? triples) && !(d.assembly ? builds)) sdks;
in builtins.all (sdk:
  let paths = map (target: packages.${"sdk-" + sdk + "-" + target}.drvPath)
    shared.${sdk}.targets;
  in builtins.length (lib.unique paths) == 1
) (builtins.attrNames shared);
# Shared exact-selection coverage checks every requested toolchain combination.
assert sample.excluded == [];
assert validate { experiment = projectSelection; plan = projectToolchains; };
assert projectToolchains.excluded == [];
assert validate { experiment = suiteSelection; plan = suitePlan; };
assert suitePlan.counts.applications == 3 && suitePlan.counts.excluded == 4;
assert builtins.length (builtins.filter (c: c.host == "macos") suitePlan.cases) == 1;
assert builtins.length (lib.unique (map (c: c.ref) suitePlan.cases)) == 1;
assert builtins.all (c: c.app == "llvm-float") (suitePlan.cases ++ suitePlan.excluded);
assert builtins.any (c: c.reasons == [ "unsupported-target" ]) suitePlan.excluded;
assert builtins.any (c: builtins.elem "unsupported-fixture-compiler" c.reasons) suitePlan.excluded;
assert validate { experiment = matrixExample; plan = matrixPlan; };
assert validate { experiment = nativeSelection; plan = nativeOnly; };
assert validate { experiment = discoverySelection; plan = nativeDiscovery; };
assert (builtins.head nativeDiscovery.cases).tests == null;
assert validate { experiment = classicSelection; plan = classicPlan; };
assert builtins.length classicPlan.cases == 2;
assert builtins.all (c: c.source.inspectVersion == c.compilerDefinition.version) classicPlan.cases;
assert builtins.length mergedLit.cases == 1;
assert (builtins.head mergedLit.cases).tests == [ "a.s" "b.s" "c.s" ];
assert builtins.length discoveredLit.cases == 1;
assert (builtins.head discoveredLit.cases).tests == null;
assert validate { experiment = overlappingLit; plan = mergedLit; };
assert validate { experiment = discoveryUnion; plan = discoveredLit; };
# All registered releases accept native discovery for every upstream project.
assert let
  suite = import ./lit-suite.nix;
  selection = {
    name = "all-compiler-sites";
    hypothesis = "Native compiler regression site selection is release-independent";
    regressions = builtins.concatMap (llvm: [
      { inherit llvm; project = "llvm"; directory = "MC/MachO"; tests = null; }
      { inherit llvm; project = "clang"; directory = "CodeGenObjC"; tests = null; }
    ]) suite.versions;
  };
  p = resolve "focused" selection;
in builtins.length p.cases == 2 * builtins.length suite.versions
  && validate { experiment = selection; plan = p; };
assert matrixPlan.excluded != [];
assert builtins.all (c: c.reasons == [ "unsupported-target" ]
  && !(builtins.elem c.target (import ../sdks.nix).${c.sdk}.targets)) matrixPlan.excluded;
assert builtins.all (c: builtins.elem c.target (import ../sdks.nix).${c.sdk}.targets)
  (builtins.filter (c: c ? ref) matrixPlan.cases);
assert let
  sdks = builtins.filter (d: d.host == "linux") (builtins.attrValues (import ../sdks.nix));
  supported = builtins.foldl' (n: d: n + builtins.length d.targets) 0 sdks;
  p = focusedPlan "sdk-comparison";
in candidateCount "sdk-comparison" == 2 * supported
  && p.counts.applications == 2 * supported + 2 * builtins.length (builtins.attrNames targets)
  && p.counts.excluded == 2 * (builtins.length (builtins.attrNames targets) * builtins.length sdks - supported)
  && builtins.all (c: c.reasons == [ "unsupported-target" ]) p.excluded;
# A suite fixture declares its upstream inputs and driver capability, not a selected toolchain.
assert builtins.all (d: builtins.attrNames d == [ "compilerExecutables" "directories" "flags" "kind" "sourceKey" ]
  && d.compilerExecutables == [ "clang" ])
  (builtins.attrValues (import ./compiler-suites.nix));
assert let
  linkers = (import ./registry.nix { experiment = null; }).linkers;
  versions = builtins.attrNames (import ./sources.nix).llvmReleases;
  first = linkers."llvm${builtins.head versions}";
  unpatched = d: d // { patches = []; upstreamPatches = []; };
in builtins.all (version: let
  patched = linkers."llvm${version}";
  upstream = unpatched patched;
in patched.patches == first.patches && patched.patches != []
  && patched.packagingPatches
  && linkers."llvm${version}-upstream" == upstream
  && linkers."llvm${version}-pristine" == (upstream // { packagingPatches = false; })
) versions
  && linkers.mold-upstream == unpatched linkers.mold
  && linkers.mold-main-upstream == (unpatched linkers.mold // { sourceKey = "mold-main"; executable = "ld64.mold"; });
assert excludedSample.counts.applications == sample.counts.applications;
assert excludedSample.counts.excluded == 1;
assert (builtins.head excludedSample.excluded).reasons == [ "unsupported-target" ];
{
  inherit registryChecks;
  scopes = map (entry: { inherit (entry.plan) scope counts; }) plans;
}
