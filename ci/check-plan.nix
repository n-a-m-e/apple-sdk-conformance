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
    && builtins.all (name: builtins.hasAttr name packages) p.dependencies
    && builtins.all (c: c ? source && !(c ? sourceKey)
      && !(c ? inspectVersion) && !(c ? runtime) && !(c ? appDefinition && c.appDefinition ? sourceKey))
      p.cases
    && builtins.all (c: (!(c ? compiler) || c.compilerDefinition == registry.compilers.${c.compiler})
      && (!(c ? linker) || c.linkerDefinition == registry.linkers.${c.linker})) p.cases
    && builtins.all (c: (c.suite or "") != "compiler-suite" ||
      (c.endian == "little"
       && (if lib.hasPrefix "arm64-" c.triple then c.processor == "aarch64" && c.architecture == "AArch64"
           else lib.hasPrefix "x86_64-" c.triple && c.processor == "x86_64" && c.architecture == "x86")
       && (if c.reference then !(c.source ? inspectVersion)
           else c.source.inspectVersion == c.compilerDefinition.version
             && builtins.elem ("lit-llvm-" + c.compilerDefinition.version) p.dependencies))) p.cases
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
in builtins.all (sdk:
  packages.${"sdk-" + sdk + "-device"}.drvPath
    == packages.${"sdk-" + sdk + "-simulator"}.drvPath
) [ "zig-darwin-014" "zig-darwin-015" "zig-darwin-016" "zig-darwin-017"
    "osxcross-open-265-core" "osxcross-open-265-full" ];
assert let registry = import ./registry.nix { experiment = null; }; in
  registry.sdks.isim.assembly.package == registry.apps.isim-pods.builderPackage;
assert let sdks = import ../sdks.nix; in
  builtins.all (name: let a = sdks.${name}.assembly; in
    a.kind != "scalino" || builtins.attrNames a.triples == lib.sort builtins.lessThan sdks.${name}.targets)
    (builtins.filter (name: sdks.${name} ? assembly) (builtins.attrNames sdks));
assert sample.counts.applications == 30;
assert sample.counts.excluded == 0;
assert builtins.length (builtins.filter (c: c.reference) sample.cases) == 6;
assert builtins.length (builtins.filter (c: !c.reference) sample.cases) == 24;
assert builtins.all (c: c.reference || c.linkerDefinition.runtime == sampleRegistry.linkers.llvm22.runtime) sample.cases;
assert projectToolchains.counts.applications == 5;
assert projectToolchains.counts.excluded == 2;
assert builtins.all (c: c.reasons == [ "unsupported-fixture-compiler-version" ]) projectToolchains.excluded;
assert validate { experiment = matrixExample; plan = matrixPlan; };
assert nativeOnly.dependencies == [ "verify-tools" ];
assert (builtins.head nativeDiscovery.cases).tests == null;
assert builtins.elem "clang-site-shell-22" nativeDiscovery.dependencies
  && builtins.elem "llvm22-clang" nativeDiscovery.dependencies;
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
assert candidateCount "minidarwin-releases" == 24;
assert candidateCount "osxcross-releases" == 74;
assert candidateCount "zig-sdks" == 32;
assert candidateCount "zig-compilers" == 32;
assert candidateCount "zig" == 8;
assert candidateCount "zig-fixtures" == 12;
assert candidateCount "zig-embed" == 16;
assert builtins.all (name:
  builtins.length (import ./scenarios.nix).${name}.applications == 1
) [ "zig" "zig-compilers" "zig-fixtures" "zig-embed" ];
assert candidateCount "open-darwin-sdks" == 20;
assert candidateCount "darling-control" == 4;
assert candidateCount "isim-samples" == 5;
assert builtins.all (name: builtins.elem name (focusedPlan "isim-samples").dependencies)
  [ "sdk-isim-simulator" "isim-distribution" "swift-624" ];
assert candidateCount "optimisation-scalino" == 18;
assert candidateCount "zig-optimisation" == 36;
assert (focusedPlan "zig-optimisation").counts.applications == 54;
assert candidateCount "llvm-more-unit-tests" == 6;
assert (focusedPlan "llvm-more-unit-tests").counts.applications == 9;
assert (focusedPlan "llvm-benchmarks").counts.applications == 6;
assert (focusedPlan "llvm-ctmark").counts.applications == 3;
assert (focusedPlan "llvm-ctmark").counts.regressions == 0;
assert builtins.length (import ./scenarios.nix).experimental.compilerSuites == 8;
assert let suites = import ./compiler-suites.nix; in
  builtins.all (name: suites.${name} == (suites.${lib.removeSuffix "-scalino" name} // { sdk = "scalino-ios"; }))
    (builtins.filter (lib.hasSuffix "-scalino") (builtins.attrNames suites));
assert (focusedPlan "macho-discovery").counts.regressions == 20;
assert (focusedPlan "macho-cross-discovery").counts.regressions == 7;
assert builtins.all (c: !(c ? discover) && !(c ? mode) && c ? tests)
  (builtins.filter (c: (c.suite or "") == "lit") (builtins.concatMap (e: e.plan.cases) plans));
assert builtins.all (c: c.source.inspectVersion == (import ./lit-suite.nix).commonVersion
  && c.linkerDefinition.release == (import ./sources.nix).llvmReleases.${c.linkerDefinition.version})
  (focusedPlan "macho-cross-discovery").cases;
assert builtins.sort builtins.lessThan (map (c: c.linker) (focusedPlan "macho-cross-discovery").cases)
  == [ "llvm17-upstream" "llvm18" "llvm19" "llvm20" "llvm21" "llvm22" "llvm23" ];
assert (focusedPlan "macho-llvm22").counts.regressions == 2;
assert builtins.all (c: c.suite == "lit" && c ? project)
  ((focusedPlan "macho-discovery").cases ++ (focusedPlan "llvm-mc-versions").cases
    ++ (focusedPlan "clang-regressions").cases);
assert builtins.elem "llvm-tblgen-22" (focusedPlan "macho-llvm22").dependencies;
assert (focusedPlan "llvm-mc-regressions").counts.regressions == 1;
assert (focusedPlan "llvm-mc-versions").counts.regressions == 3;
assert (focusedPlan "llvm-macho-inspection").counts.regressions == 9;
assert builtins.all (c: c.project == "llvm" && c.tests == null
  && builtins.elem c.directory [ "tools/llvm-objdump/MachO" "tools/llvm-readobj/MachO" "tools/llvm-lipo" ])
  (focusedPlan "llvm-macho-inspection").cases;
assert builtins.all (version: builtins.elem ("llvm-site-shell-" + version)
  (focusedPlan "llvm-mc-versions").dependencies) [ "21" "22" "23" ];
assert (focusedPlan "llvm-codegen-regressions").counts.regressions == 2;
assert (focusedPlan "llvm-codegen-versions").counts.regressions == 6;
assert let cases = (focusedPlan "llvm-codegen-versions").cases;
  versions = (import ./lit-suite.nix).compilerSiteVersions;
  control = (focusedPlan "llvm-codegen-regressions").cases;
in builtins.all (version:
  let selected = builtins.filter (c: c.source.inspectVersion == version) cases;
      selection = cs: map (c: { inherit (c) project directory tests; }) cs;
  in selection selected == selection control
    && builtins.all (c: builtins.elem ("lit-llvm-" + version)
      (focusedPlan "llvm-codegen-versions").dependencies) selected
) versions;
assert (focusedPlan "clang-regressions").counts.regressions == 3;
assert (focusedPlan "clang-regression-versions").counts.regressions == 9;
assert let cases = (focusedPlan "clang-regression-versions").cases;
  versions = (import ./lit-suite.nix).compilerSiteVersions;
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
  && builtins.elem name sample.dependencies
) (builtins.attrNames removed)) (builtins.attrNames padding);
{
  inherit registryChecks;
  scopes = map (entry: { inherit (entry.plan) scope counts; }) plans;
}
