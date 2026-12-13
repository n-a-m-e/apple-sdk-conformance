{ lib, scope ? "smoke", experiment ? import ./experiment.nix }:
let
  inherit (import ./registry.nix { inherit experiment; }) sdks linkers compilers apps;
  sources = import ./sources.nix;
  focused = scope == "focused";
  profile = (import ../minimal-build-profiles.nix).handmade;
  inherit (profile) targets;
  levels = { smoke = 0; full = 1; experimental = 2; };
  toolchain = { sdk, target, compiler, linker }: {
    inherit sdk target compiler linker;
    triple = targets.${target};
    host = sdks.${sdk}.host;
    runner = { linux = "ubuntu-24.04"; macos = "macos-26"; }.${sdks.${sdk}.host};
    reference = sdks.${sdk}.host == "macos";
    sdkDefinition = sdks.${sdk};
    compilerDefinition = compilers.${compiler};
    linkerDefinition = linkers.${linker};
  };
  makeCase = { app, target, sdk, compiler, linker }:
  let
    a = apps.${app}; s = sdks.${sdk}; l = linkers.${linker}; cc = compilers.${compiler};
    reasons = (if !(builtins.elem target (a.targets or (builtins.attrNames targets))) then [ "unsupported-fixture-target" ] else [])
      ++ (if !(builtins.elem s.host (a.allowedHosts or [ "linux" "macos" ])) then [ "unsupported-fixture-host" ] else [])
      ++ (if !(builtins.elem sdk (a.allowedSdks or (builtins.attrNames sdks))) then [ "unsupported-fixture-sdk" ] else [])
      ++ lib.optional (!(builtins.elem cc.executable (a.compilerExecutables or [ cc.executable ]))) "unsupported-fixture-compiler"
      ++ lib.optional (!(builtins.elem l.executable (a.linkerExecutables or [ l.executable ]))) "unsupported-fixture-linker"
      ++ lib.optional (s.host == "linux" && a ? minimumLinuxLLVM
        && (!(cc ? version) || lib.versionOlder cc.version a.minimumLinuxLLVM)) "unsupported-fixture-compiler-version"
      ++ lib.optional (s.host == "linux" && a ? minimumLinuxLLVM
        && (!(l ? version) || lib.versionOlder l.version a.minimumLinuxLLVM)) "unsupported-fixture-linker-version"
      ++ (if !(builtins.elem target s.targets) then [ "unsupported-target" ] else [])
      ++ (if !(builtins.elem s.host l.hosts) then [ "unsupported-linker-host" ] else [])
      ++ (if !(builtins.elem s.host cc.hosts) then [ "unsupported-compiler-host" ] else []);
    id = builtins.concatStringsSep "-" [ app target sdk compiler linker ];
    ref = builtins.concatStringsSep "-" [ app target "apple" cc.baseline l.baseline ];
  in if reasons != [] then { inherit id app target sdk compiler linker reasons; } else
     (toolchain { inherit sdk target compiler linker; }) // {
       inherit id app ref;
       profile = { inherit (profile) deploymentVersion sdkVersion;
         metadataFlags = lib.optionals (s.host == "linux") (a.metadataFlags or []); };
       appDefinition = builtins.removeAttrs a [ "sourceKey" "files" "metadataFlags" ]
         // lib.optionalAttrs (a ? files) { file = a.files.${target}; };
       source = lib.optionalAttrs (a ? sourceKey) { inherit (a) sourceKey; uri = sources.uri a.sourceKey; };
       products = lib.optional (a.kind == "direct") "main.o" ++ [ "executable" ] ++ lib.optional a.bundle "payload.tar";
     };
  referenceFor = c: {
    inherit (c) app target;
    sdk = "apple"; compiler = compilers.${c.compiler}.baseline; linker = linkers.${c.linker}.baseline;
  };
  distinct = rows: builtins.attrValues (builtins.listToAttrs (map (c: { name = c.id; value = c; }) rows));
  scenarios = import ./scenarios.nix;
  expand = s:
    let dimensions = {
      app = s.apps; target = s.targets; sdk = s.sdks; linker = s.linkers;
      compiler = s.compilers;
    }; in
    assert builtins.attrNames s == [ "apps" "compilers" "linkers" "sdks" "targets" ];
    assert builtins.all (xs: builtins.isList xs && xs != [] && unique xs
      && builtins.all builtins.isString xs) (builtins.attrValues dimensions);
    lib.mapCartesianProduct (c: c) dimensions;
  selected = if focused then experiment.scenarios or []
    else builtins.filter (level: levels.${level} <= levels.${scope}) [ "smoke" "full" "experimental" ];
  select = key: builtins.concatMap (level: scenarios.${level}.${key} or []) selected
    ++ lib.optionals focused (experiment.${key} or []);
  applicationGroups = select "applications";
  requestedRows = map makeCase (lib.unique (builtins.concatMap expand applicationGroups
    ++ (if focused then experiment.cases or [] else [])));
  requested = map (c: c.id) requestedRows;
  # Keep structural exclusions, but never exclude a suspected build failure.
  # A candidate is executable only when its matching reference is also valid.
  paired = map (c: if c ? reasons then c else
    let ref = makeCase (referenceFor c); in
    if ref ? reasons then {
      inherit (c) id app target sdk compiler linker;
      reasons = map (r: "reference-" + r) ref.reasons;
    } else c) requestedRows;
  partitioned = builtins.partition (c: c ? reasons) paired;
  excluded = partitioned.right;
  eligible = partitioned.wrong;
  applicationCases = distinct (eligible ++ map (c: makeCase (referenceFor c)) eligible);
  suite = import ./lit-suite.nix;
  # lit owns test formats and discovery; only constrain paths to the source tree.
  safeTestPath = path: builtins.match "([A-Za-z0-9_+-][A-Za-z0-9_.+-]*/)*[A-Za-z0-9_+-][A-Za-z0-9_.+-]*" path != null
    && !(builtins.elem "Inputs" (lib.splitString "/" path));
  validTests = tests: tests != [] && unique tests && builtins.all safeTestPath tests;
  regressionRequests = lib.unique (select "regressions");
  classic = builtins.fromJSON (builtins.readFile ../tests/ld64-regressions.json);
  classicRequests = builtins.filter (r: !(r ? llvm)) regressionRequests;
  classicCases = map (r:
    let inherit (r) compiler linker; cc = compilers.${compiler}; in
    assert builtins.attrNames r == [ "compiler" "linker" ] && linkers.${linker}.kind == "cctools";
    assert cc.executable == "clang" && cc ? version && builtins.elem "linux" cc.hosts;
    { id = "ld64-" + linker + "-" + compiler; inherit linker compiler;
      runner = "ubuntu-24.04"; suite = "classic-ld64";
      tests = classic.tests; target = classic.target;
      source = { sourceKey = classic.source; uri = sources.uri classic.source; inherit (classic) release;
        inspectVersion = compilers.${compiler}.version; };
      linkerDefinition = linkers.${r.linker};
      compilerDefinition = compilers.${compiler}; }
  ) classicRequests;
  # Every lit request names its upstream source release, project, directory and
  # selection. A null test list delegates discovery to lit itself.
  litRequests = map (r:
    let
      inherit (r) llvm project directory tests;
      compiler = "llvm" + llvm + "-clang";
      lld = project == "lld";
    in
    assert builtins.attrNames r == ([ "directory" ] ++ lib.optional lld "linker" ++ [ "llvm" "project" "tests" ]);
    assert builtins.elem llvm suite.versions && builtins.elem project [ "llvm" "clang" "lld" ];
    assert lld || builtins.elem llvm suite.compilerSiteVersions;
    assert !lld || linkers.${r.linker}.kind == "lld";
    assert safeTestPath directory;
    assert tests == null || validTests tests;
    {
      id = "lit-" + project + "-" + llvm + "-" + builtins.replaceStrings [ "/" ] [ "-" ] directory
        + lib.optionalString lld ("-" + r.linker);
      suite = "lit"; runner = "ubuntu-24.04";
      inherit project directory tests;
      source = suite.matching.${llvm};
    } // lib.optionalAttrs lld {
      inherit (r) linker;
      linkerDefinition = linkers.${r.linker};
    } // lib.optionalAttrs (project == "clang") {
      inherit compiler;
      compilerDefinition = compilers.${compiler};
    }
  ) (builtins.filter (r: r ? llvm) regressionRequests);
  # One measurement per upstream directory and toolchain. Native discovery
  # covers explicit selections; otherwise take the union of requested files.
  litCases = lib.mapAttrsToList (_: rows: let
    first = builtins.head rows;
    identity = c: builtins.removeAttrs c [ "tests" ];
  in assert builtins.all (c: identity c == identity first) rows;
    first // {
      tests = if builtins.any (c: c.tests == null) rows then null
        else lib.unique (builtins.concatMap (c: c.tests) rows);
    }) (builtins.groupBy (c: c.id) litRequests);
  compilerSuites = import ./compiler-suites.nix;
  compilerRequests = lib.unique (select "compilerSuites");
  compilerCases = map (name: let
    s = compilerSuites.${name};
    baselineCompiler = compilers.${s.compiler}.baseline;
    baselineLinker = linkers.${s.linker}.baseline;
    # CMake needs a target processor for its platform configuration; upstream
    # test-suite determines ARCH and ENDIAN from the selected compiler.
    arch = builtins.head (lib.splitString "-" targets.${s.target});
    processor = { arm64 = "aarch64"; x86_64 = "x86_64"; }.${arch};
    referenceConfig = { inherit processor; inherit (s) sourceKey directories flags;
      uri = sources.uri s.sourceKey; triple = targets.${s.target};
      compiler = baselineCompiler; linker = baselineLinker; };
  in (builtins.removeAttrs s [ "sourceKey" ]) // (toolchain { inherit (s) sdk target compiler linker; }) // {
    inherit processor;
    id = "compiler-suite-" + name;
    ref = "compiler-suite-apple-" + s.target + "-" + builtins.substring 0 24 (builtins.hashString "sha256" (builtins.toJSON referenceConfig));
    suite = "compiler-suite";
    source = { inherit (s) sourceKey; uri = sources.uri s.sourceKey;
      inspectVersion = compilers.${s.compiler}.version; };
  }) compilerRequests;
  compilerReferences = distinct (map (c: let
    compiler = compilers.${c.compiler}.baseline;
    linker = linkers.${c.linker}.baseline;
  in c // (toolchain { sdk = "apple"; inherit (c) target; inherit compiler linker; }) // {
    id = c.ref;
    source = builtins.removeAttrs c.source [ "inspectVersion" ];
  }) compilerCases);
  cases = applicationCases ++ compilerCases ++ compilerReferences ++ litCases ++ classicCases;
  ids = cs: map (c: c.id) cs;
  unique = xs: builtins.length xs == builtins.length (lib.uniqueStrings xs);
  # Up to 128 shards per runner label, two jobs per shard. Matrices carry
  # only shard coordinates; workers read full definitions from the archived plan.
  shards = lib.concatLists (lib.mapAttrsToList (runner: rows:
    let n = builtins.length rows;
        size = builtins.div (n + 127) 128;
    in builtins.genList (i: {
      id = runner + "-" + toString i;
      inherit runner;
      caseIds = ids (lib.sublist (i * size) size rows);
    }) (builtins.div (n + size - 1) size)
  ) (builtins.groupBy (c: c.runner) cases));
  linuxCases = builtins.filter (c: c.runner == "ubuntu-24.04") cases;
  dependencies = lib.unique ([ "verify-tools" ] ++ lib.optional (linuxCases != []) "worker-tools"
    ++ builtins.concatMap (c:
      let
        app = c.appDefinition or {};
        inherit (c) source;
        version = source.inspectVersion or null;
      in lib.optional (source ? sourceKey) ("source-" + source.sourceKey)
        ++ lib.optional (c ? compiler) c.compiler
        ++ lib.optional (c ? linker) c.linker
        ++ lib.optional (c ? sdk) ("sdk-" + c.sdk + "-" + c.target)
        ++ lib.optional (app ? builderPackage) app.builderPackage
        ++ lib.optional (app ? swiftPackage) app.swiftPackage
        ++ lib.optional (version != null) ("lit-llvm-" + version)
        ++ lib.optionals (c ? project) [ ("llvm-tblgen-" + version) (c.project + "-site-shell-" + version) ]
    ) linuxCases);
  matrix = runner: { include = builtins.concatMap (s: map (replica: { shard = s.id; inherit replica; inherit (s) runner; }) [ 1 2 ])
    (builtins.filter (s: s.runner == runner) shards); };
  linux = matrix "ubuntu-24.04";
  macos = matrix "macos-26";
in
assert builtins.hasAttr scope levels || (focused && experiment != null);
assert builtins.all (level: builtins.hasAttr level scenarios
  && builtins.all (key: builtins.elem key [ "applications" "regressions" "compilerSuites" ])
    (builtins.attrNames scenarios.${level})) selected;
assert unique requested;
assert builtins.sort builtins.lessThan (ids eligible ++ ids excluded)
  == builtins.sort builtins.lessThan requested;
assert builtins.all (c: builtins.elem c.id (ids applicationCases)) eligible;
assert !focused || (requested != [] || cases != []);
assert unique (ids cases);
assert builtins.all (c: !(c ? ref) || builtins.any (r: (r.reference or false) && r.id == c.ref) cases) cases;
assert builtins.all (m: builtins.length m.include <= 256) [ linux macos ];
assert builtins.sort builtins.lessThan (builtins.concatMap (s: s.caseIds) shards) == builtins.sort builtins.lessThan (ids cases);
{ inherit scope selected cases excluded shards dependencies;
  experiment = if focused then { inherit (experiment) name hypothesis; } else null;
  inherit linux macos;
  counts = {
    applications = builtins.length (builtins.filter (c: c ? ref) cases);
    regressions = builtins.length (builtins.filter (c: !(c ? ref)) cases);
    excluded = builtins.length excluded;
  };
}
