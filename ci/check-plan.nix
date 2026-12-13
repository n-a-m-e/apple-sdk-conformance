{ inputs, pkgs ? inputs.nixpkgs.legacyPackages.x86_64-linux }:
let
  inherit (pkgs) lib;
  active = import ./experiment.nix;
  scopes = [ "smoke" "full" "experimental" ];
  example = import ../experiment.example.nix;
  resolve = scope: experiment: import ./plan.nix { inherit lib scope experiment; };
  plans = map (scope: { experiment = null; plan = resolve scope null; }) scopes
    ++ [{ experiment = example; plan = resolve "focused" example; }]
    ++ map (scenario: let e = {
      name = scenario; hypothesis = "Structural check of focused selection";
      scenarios = [ scenario ];
    }; in { experiment = e; plan = resolve "focused" e; }) (lib.subtractLists scopes (builtins.attrNames (import ./scenarios.nix)))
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
    && builtins.all (name: builtins.hasAttr name packages) p.dependencies
    # Check the actual dependency contract for every resolved case, not
    # individual named scenarios. Reference-only plans need no Linux roots.
    && (builtins.elem "worker-tools" p.dependencies) == builtins.any (c: !(c.reference or false)) p.cases
    && builtins.elem "verify-tools" p.dependencies
    && builtins.all (c: let
      app = c.appDefinition or {};
      v = c.source.inspectVersion or null;
      required = lib.optional (c ? sdk) ("sdk-" + c.sdk + "-" + c.target)
        ++ lib.optional (c ? compiler) c.compiler
        ++ lib.optional (c ? linker) c.linker
        ++ lib.optional (c.source ? sourceKey) ("source-" + c.source.sourceKey)
        ++ lib.optional (app ? builderPackage) app.builderPackage
        ++ lib.optional (app ? swiftPackage) app.swiftPackage
        ++ lib.optional (v != null) ("lit-llvm-" + v)
        ++ lib.optionals (c ? project) [ ("llvm-tblgen-" + v) (c.project + "-site-shell-" + v) ];
    in (c.reference or false) || builtins.all (name: builtins.elem name p.dependencies) required) p.cases
    && (builtins.any (c: !(c.reference or false)) p.cases || p.dependencies == [ "verify-tools" ])
    && builtins.all (c: c ? source && !(c ? sourceKey)
      && !(c ? inspectVersion) && !(c ? appDefinition && c.appDefinition ? sourceKey))
      p.cases
    && builtins.all (c: !(c ? appDefinition) || builtins.attrNames c.profile == [ "deploymentVersion" "metadataFlags" "sdkVersion" ]) p.cases
    && builtins.all (c: let a = registry.apps.${c.app}; in
      c.appDefinition == (builtins.removeAttrs a [ "sourceKey" "files" "metadataFlags" "products" ]
        // lib.optionalAttrs (a ? files) { file = a.files.${c.target}; })
      && c.profile.metadataFlags == lib.optionals (c.host == "linux") (a.metadataFlags or [])
      && builtins.elem a.kind [ "direct" "xcode-project" ]
      && c.products == a.products && builtins.elem "executable" c.products
      && (builtins.elem "main.o" c.products) == (a.kind == "direct")
      && (builtins.elem "payload.tar" c.products) == (a.kind == "xcode-project" || a ? plist))
      (builtins.filter (c: c ? appDefinition) p.cases)
    && builtins.all (c: !(c ? sdk) || c.reference == (registry.sdks.${c.sdk}.host == "macos")) p.cases
    && builtins.all (c: !(c ? appDefinition && c.appDefinition ? builderPackage)
      || c.reference || !(c.sdkDefinition.assembly ? package)
      || c.sdkDefinition.assembly.package == c.appDefinition.builderPackage) p.cases
    && builtins.all (c: (!(c ? compiler) || (c.compilerDefinition == registry.compilers.${c.compiler}
      && !(c.compilerDefinition ? kind)
      && builtins.elem (if c.reference or false then "macos" else "linux") c.compilerDefinition.hosts))
      && (!(c ? linker) || (c.linkerDefinition == registry.linkers.${c.linker}
      && builtins.elem (if c.reference or false then "macos" else "linux") c.linkerDefinition.hosts))) p.cases
    && builtins.all (c: (c.suite or "") != "compiler-suite" ||
      (!(c ? endian) && !(c ? architecture)
       && (if lib.hasPrefix "arm64-" c.triple then c.processor == "aarch64"
           else lib.hasPrefix "x86_64-" c.triple && c.processor == "x86_64")
       && (if c.reference then !(c.source ? inspectVersion)
           else c.source.inspectVersion == c.compilerDefinition.version))) p.cases
    && builtins.all (s:
      lib.sort builtins.lessThan (map (r: r.replica) (builtins.filter (r: r.shard == s.id) replicas)) == [ 1 2 ]) p.shards;
  registryChecks = import ./check-registry.nix;
  sample = resolve "focused" example;
  excludedSample = resolve "focused" (example // { cases = (example.cases or []) ++ [
    { app = "handmade"; sdk = "isim"; target = "device"; compiler = "llvm22-clang"; linker = "llvm22-upstream"; }
  ]; });
  sampleRegistry = import ./registry.nix { experiment = example; };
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
    name = "project-toolchains"; hypothesis = "Select project tools by upstream requirements";
    applications = [{
      apps = [ "isim-pods" ]; targets = [ "simulator" ]; sdks = [ "isim" ];
      compilers = [ "llvm20-clang" "llvm21-clang" "llvm23-clang" ];
      linkers = [ "llvm21-upstream" "llvm23-pristine" ];
    }];
  };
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
    (e: e.plan.scope == "focused" && e.plan.selected == [ scenario ]
      && e.plan.experiment.name == scenario) plans)).plan;
  candidateCount = scenario: builtins.length (builtins.filter (c: c ? ref && !c.reference) (focusedPlan scenario).cases);
in
assert builtins.all validate plans;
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
    d.host == "linux" && !(d ? assets) && !(d.assembly ? triples)) sdks;
in builtins.all (sdk:
  let paths = map (target: packages.${"sdk-" + sdk + "-" + target}.drvPath)
    shared.${sdk}.targets;
  in builtins.length (lib.unique paths) == 1
) (builtins.attrNames shared);
assert sample.counts.applications == 30;
assert sample.counts.excluded == 0;
assert builtins.length (builtins.filter (c: c.reference) sample.cases) == 6;
assert builtins.length (builtins.filter (c: !c.reference) sample.cases) == 24;
assert projectToolchains.counts.applications == 5;
assert projectToolchains.counts.excluded == 2;
assert builtins.all (c: c.reasons == [ "unsupported-fixture-compiler-version" ]) projectToolchains.excluded;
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
assert builtins.length (builtins.filter (c: c.reference) matrixPlan.cases) == 2;
assert builtins.all (c: c.reasons == [ "unsupported-target" ]) matrixPlan.excluded;
assert let
  sdks = builtins.filter (d: d.host == "linux") (builtins.attrValues (import ../sdks.nix));
  supported = builtins.foldl' (n: d: n + builtins.length d.targets) 0 sdks;
  p = focusedPlan "sdk-comparison";
in candidateCount "sdk-comparison" == 2 * supported
  && p.counts.applications == 2 * supported + 6
  && p.counts.excluded == 2 * (3 * builtins.length sdks - supported)
  && builtins.all (c: c.reasons == [ "unsupported-target" ]) p.excluded;
assert let suites = import ./compiler-suites.nix; in
  builtins.all (name: suites.${name} == (suites.${lib.removeSuffix "-scalino" name} // { sdk = "scalino-ios"; }))
    (builtins.filter (lib.hasSuffix "-scalino") (builtins.attrNames suites));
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
  (builtins.filter (name: linkers.${name}.kind == "lld") (builtins.attrNames linkers));
assert builtins.all (c: c.source.inspectVersion == (import ./lit-suite.nix).commonVersion
  && c.linkerDefinition.release == (import ./sources.nix).llvmReleases.${c.linkerDefinition.version})
  (focusedPlan "macho-cross-discovery").cases;
assert builtins.sort builtins.lessThan (map (c: c.linker) (focusedPlan "macho-cross-discovery").cases)
  == (let linkers = import ./linkers.nix; in
    builtins.filter (name: linkers.${name}.kind == "lld") (builtins.attrNames linkers));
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
  && linkers.mold-main-upstream == (unpatched linkers.mold // { sourceKey = "mold-main"; });
assert builtins.all (c: c.suite == "lit" && c ? project)
  ((focusedPlan "macho-discovery").cases ++ (focusedPlan "llvm-mc-versions").cases
    ++ (focusedPlan "clang-regressions").cases);
assert builtins.all (c: c.project == "llvm" && c.tests == null
  && builtins.elem c.directory [ "tools/llvm-objdump/MachO" "tools/llvm-readobj/MachO" "tools/llvm-lipo" ])
  (focusedPlan "llvm-macho-inspection").cases;
assert let cases = (focusedPlan "llvm-codegen-versions").cases;
  versions = lib.unique (map (c: c.source.inspectVersion) cases);
  control = (focusedPlan "llvm-codegen-regressions").cases;
in builtins.all (version:
  let selected = builtins.filter (c: c.source.inspectVersion == version) cases;
      selection = cs: map (c: { inherit (c) project directory tests; }) cs;
  in selection selected == selection control
) versions;
assert let cases = (focusedPlan "clang-regression-versions").cases;
  versions = lib.unique (map (c: c.source.inspectVersion) cases);
  control = (focusedPlan "clang-regressions").cases;
in builtins.all (version:
  let selected = builtins.filter (c: c.source.inspectVersion == version) cases;
      selection = cs: map (c: { inherit (c) project directory tests; }) cs;
  in selection selected == selection control
    && builtins.all (c: c.compiler == "llvm" + version + "-clang") selected
) versions;
assert excludedSample.counts.applications == sample.counts.applications;
assert excludedSample.counts.excluded == 1;
assert (builtins.head excludedSample.excluded).reasons == [ "unsupported-target" ];
assert let
  base = sampleRegistry.linkers.llvm22;
  header = "patches/llvm-22-header-reservation.patch";
  stub = "patches/llvm-22-stub-alignment.patch";
  padding = { device = "20"; simulator = "50"; simulator-arm64 = "30"; };
  removed = { header = [ header ]; stub = [ stub ]; both = [ header stub ]; };
in builtins.all (target: builtins.all (mode: let
  name = "llvm22-native-" + mode + "-" + target;
  d = sampleRegistry.linkers.${name};
in d.patches == builtins.filter (p: !(builtins.elem p.path removed.${mode})) base.patches
  && d.linkFlags == base.linkFlags
    ++ lib.optionals (builtins.elem header removed.${mode}) [ "-headerpad" padding.${target} ]
    ++ lib.optionals (builtins.elem stub removed.${mode} && target == "simulator") [ "-sectalign" "__TEXT" "__stubs" "2" ]
  && builtins.removeAttrs d [ "patches" "linkFlags" ] == builtins.removeAttrs base [ "patches" "linkFlags" ]
) (builtins.attrNames removed)) (builtins.attrNames padding);
{
  inherit registryChecks;
  scopes = map (entry: { inherit (entry.plan) scope counts; }) plans;
}
