{ inputs, pkgs ? inputs.nixpkgs.legacyPackages.x86_64-linux }:
let
  inherit (pkgs) lib;
  active = import ./experiment.nix;
  scopes = [ "smoke" "full" "experimental" ];
  example = import ../experiment.example.nix;
  resolve = scope: experiment: import ./plan.nix { inherit lib scope experiment; };
  focusedNames = lib.subtractLists scopes (builtins.attrNames (import ./scenarios.nix));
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
      matrices = [ p.linux p.macos ];
      replicas = builtins.concatMap (m: m.include) matrices;
    in
    builtins.deepSeq p true
    && p.counts.applications + p.counts.regressions == builtins.length p.cases
    && p.counts.excluded == builtins.length p.excluded
    && builtins.all (row: row.reasons != []) p.excluded
    && (p.cases ++ p.excluded) != []
    && builtins.length (lib.unique (map (c: c.id) p.cases)) == builtins.length p.cases
    && builtins.all (c: !(c ? ref) || builtins.any (r: r.id == c.ref && r.host == "macos") p.cases) p.cases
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
        "sourceKey" "files" "metadataFlags" "targets" "compilerExecutables" "linkerExecutables"
      ]
        // lib.optionalAttrs (a ? files) { file = a.files.${c.target}; })
      && c.profile.metadataFlags == lib.optionals (c.host == "linux") (a.metadataFlags or [])
      && builtins.elem a.kind [ "direct" "xcode-project" ]
      && builtins.elem "executable" c.products
      && (builtins.elem "main.o" c.products) == (a.kind == "direct")
      && (builtins.elem "payload.tar" c.products) == (a.kind == "xcode-project" || a ? plist))
      (builtins.filter (c: c ? appDefinition) p.cases)
    && builtins.all (c: builtins.elem c.host [ "linux" "macos" ]
      && (!(c ? sdk) || c.host == registry.sdks.${c.sdk}.host)
      && (c ? sdk || c.host == "linux")) p.cases
    && builtins.all (c: (!(c ? compiler) || (c.compilerDefinition == registry.compilers.${c.compiler}
      && builtins.elem c.host c.compilerDefinition.hosts))
      && (!(c ? linker) || (c.linkerDefinition == registry.linkers.${c.linker}
      && builtins.elem c.host c.linkerDefinition.hosts))) p.cases
    && builtins.all (c: (c.suite or "") != "compiler-suite" ||
      (if c.host == "macos" then !(c.source ? inspectVersion)
       else c.source.inspectVersion == c.compilerDefinition.version)) p.cases
    && builtins.all (s:
      builtins.all (c: !(builtins.elem c.id s.caseIds)
        || s.runner == { linux = "ubuntu-24.04"; macos = "macos-26"; }.${c.host}) p.cases
      && lib.sort builtins.lessThan (map (r: r.replica) (builtins.filter (r: r.shard == s.id) replicas)) == [ 1 2 ]) p.shards;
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
  projectToolchains = resolve "focused" {
    name = "project-toolchains"; hypothesis = "Independent SDK, compiler and linker selection without version exclusions";
    applications = [{
      apps = [ "isim-pods" ]; targets = [ "simulator" ]; sdks = [ "isim" "scalino-ios" "zig-darwin-017" ];
      compilers = [ "llvm20-clang" "llvm21-clang" "llvm23-clang" ];
      linkers = [ "llvm20-upstream" "llvm21-upstream" "llvm23-pristine" ];
    }];
  };
  suiteSelection = {
    name = "suite-toolchains"; hypothesis = "CMake suites share application eligibility and reference selection";
    compilerSuites = [{
      fixtures = [ "llvm-float" ]; targets = [ "device" ]; sdks = [ "isim" "scalino-ios" ];
      compilers = [ "llvm22-clang" "llvm23-clang" "tinycc" ]; linkers = [ "llvm22-upstream" ];
    } {
      fixtures = [ "llvm-float" ]; targets = [ "device" ]; sdks = [ "apple" ];
      compilers = [ "apple-clang" ]; linkers = [ "apple-modern" ];
    }];
  };
  suitePlan = resolve "focused" suiteSelection;
  nativeOnly = resolve "focused" {
    name = "native-only"; hypothesis = "Apple references do not prepare Linux dependencies";
    cases = [{ app = "minimal"; target = "device"; sdk = "apple"; compiler = "apple-clang"; linker = "apple-modern"; }];
  };
  nativeDiscovery = resolve "focused" {
    name = "native-discovery"; hypothesis = "lit discovers tests outside the former directory allowlist";
    regressions = [{ llvm = "22"; project = "clang"; directory = "Sema"; tests = null; }];
  };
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
  discoveredLit = resolve "focused" (overlappingLit // {
    regressions = overlappingLit.regressions ++ [{ llvm = "22"; project = "llvm"; directory = "MC/MachO"; tests = null; }];
  });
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
# Validate the example against its declared Cartesian selections rather than
# maintaining a second inventory of layout variants.
assert sample.counts.excluded == 0;
assert builtins.length (builtins.filter (c: c.host == "linux") sample.cases)
  == builtins.foldl' (n: a: n + builtins.foldl' (m: xs: m * builtins.length xs) 1
    (builtins.attrValues a)) 0 example.applications;
assert projectToolchains.counts.applications == 28;
assert projectToolchains.counts.excluded == 0;
assert builtins.length (builtins.filter (c: c.host == "linux"
  && c.compilerDefinition.version == "20" && c.linkerDefinition.version == "20")
  projectToolchains.cases) == 3;
assert builtins.sort builtins.lessThan (lib.unique (map (c: c.sdk)
  (builtins.filter (c: c.host == "linux") projectToolchains.cases)))
  == [ "isim" "scalino-ios" "zig-darwin-017" ];
assert validate { experiment = suiteSelection; plan = suitePlan; };
assert suitePlan.counts.applications == 3 && suitePlan.counts.excluded == 4;
assert builtins.length (builtins.filter (c: c.host == "macos") suitePlan.cases) == 1;
assert builtins.length (lib.unique (map (c: c.ref) suitePlan.cases)) == 1;
assert builtins.all (c: c.fixture == "llvm-float") (suitePlan.cases ++ suitePlan.excluded);
assert builtins.any (c: c.reasons == [ "unsupported-target" ]) suitePlan.excluded;
assert builtins.any (c: builtins.elem "unsupported-fixture-compiler" c.reasons) suitePlan.excluded;
assert validate { experiment = matrixExample; plan = matrixPlan; };
assert validate { experiment = null; plan = nativeOnly; };
assert validate { experiment = null; plan = nativeDiscovery; };
assert (builtins.head nativeDiscovery.cases).tests == null;
assert validate { experiment = classicSelection; plan = classicPlan; };
assert builtins.length classicPlan.cases == 2;
assert builtins.all (c: c.source.inspectVersion == c.compilerDefinition.version) classicPlan.cases;
assert builtins.length mergedLit.cases == 1;
assert (builtins.head mergedLit.cases).tests == [ "a.s" "b.s" "c.s" ];
assert builtins.length discoveredLit.cases == 1;
assert (builtins.head discoveredLit.cases).tests == null;
assert validate { experiment = overlappingLit; plan = mergedLit; };
# All registered releases accept native discovery for every upstream project.
assert let
  suite = import ./lit-suite.nix;
  p = resolve "focused" {
    name = "all-compiler-sites";
    hypothesis = "Native compiler regression site selection is release-independent";
    regressions = builtins.concatMap (llvm: [
      { inherit llvm; project = "llvm"; directory = "MC/MachO"; tests = null; }
      { inherit llvm; project = "clang"; directory = "CodeGenObjC"; tests = null; }
    ]) suite.versions;
  };
in builtins.length p.cases == 2 * builtins.length suite.versions
  && validate { experiment = null; plan = p; };
assert matrixPlan.counts.applications == 8;
assert matrixPlan.counts.excluded == 2;
assert builtins.length (builtins.filter (c: c.host == "macos") matrixPlan.cases) == 2;
assert builtins.all (c: c.reasons == [ "unsupported-target" ]) matrixPlan.excluded;
assert let
  sdks = builtins.filter (d: d.host == "linux") (builtins.attrValues (import ../sdks.nix));
  supported = builtins.foldl' (n: d: n + builtins.length d.targets) 0 sdks;
  p = focusedPlan "sdk-comparison";
in candidateCount "sdk-comparison" == 2 * supported
  && p.counts.applications == 2 * supported + 6
  && p.counts.excluded == 2 * (3 * builtins.length sdks - supported)
  && builtins.all (c: c.reasons == [ "unsupported-target" ]) p.excluded;
# A suite fixture owns its upstream directories and flags, not a selected toolchain.
assert builtins.all (d: builtins.attrNames d == [ "directories" "flags" "sourceKey" ])
  (builtins.attrValues (import ./compiler-suites.nix));
# The experimental sweep contains the same explicit test inventory for every
# linker against both its own release and the common source release.
assert let
  suite = import ./lit-suite.nix;
  linkers = import ./linkers.nix;
  cases = (resolve "experimental" null).cases;
in builtins.all (name: builtins.all (version: builtins.any (c:
  (c.suite or "") == "lit" && c.project == "lld" && c.linker == name
  && c.source.inspectVersion == version && c.tests == suite.tests) cases)
  (lib.unique [ suite.commonVersion linkers.${name}.version ]))
  (builtins.filter (name: linkers.${name}.executable == "ld64.lld") (builtins.attrNames linkers));
assert builtins.all (c: c.source.inspectVersion == (import ./lit-suite.nix).commonVersion
  && c.linkerDefinition.release == (import ./sources.nix).llvmReleases.${c.linkerDefinition.version})
  (focusedPlan "macho-cross-discovery").cases;
assert builtins.sort builtins.lessThan (map (c: c.linker) (focusedPlan "macho-cross-discovery").cases)
  == (let linkers = import ./linkers.nix; in
    builtins.filter (name: linkers.${name}.executable == "ld64.lld") (builtins.attrNames linkers));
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
# Every release in each identical-file comparison must select the same
# inventory; compare groups directly, without a separate single-release scenario.
assert builtins.all (scenario: let
  cases = (focusedPlan scenario).cases;
  groups = builtins.attrValues (builtins.groupBy (c: c.source.inspectVersion) cases);
  selection = rows: map (c: { inherit (c) project directory tests; }) rows;
in groups != [] && builtins.all (rows: selection rows == selection (builtins.head groups)) groups
  && builtins.all (c: c.project != "clang" || c.compilerDefinition.version == c.source.inspectVersion) cases
) [ "llvm-codegen-versions" "clang-regression-versions" ];
assert excludedSample.counts.applications == sample.counts.applications;
assert excludedSample.counts.excluded == 1;
assert (builtins.head excludedSample.excluded).reasons == [ "unsupported-target" ];
{
  inherit registryChecks;
  scopes = map (entry: { inherit (entry.plan) scope counts; }) plans;
}
