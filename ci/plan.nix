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
    inherit (linkers.${linker}) runtime;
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
       inherit id app ref profile;
       appDefinition = builtins.removeAttrs a [ "sourceKey" ];
       source = lib.optionalAttrs (a ? sourceKey) { inherit (a) sourceKey; uri = sources.uri a.sourceKey; };
       products = (if a.kind == "xcode-project" then [] else [ "main.o" ]) ++ [ "executable" ] ++ lib.optional a.bundle "payload.tar";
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
  select = key: builtins.concatMap (level: scenarios.${level}.${key}) selected;
  applicationGroups = select "applications" ++ (if focused then experiment.applications or [] else []);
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
  excluded = builtins.filter (c: c ? reasons) paired;
  eligible = builtins.filter (c: !(c ? reasons)) paired;
  cases = distinct (eligible ++ map (c: makeCase (referenceFor c)) eligible);
  native = builtins.filter (c: c.reference) cases;
  suite = import ./lit-suite.nix;
  # lit owns test formats and discovery; only constrain paths to the source tree.
  safeTestPath = path: builtins.match "([A-Za-z0-9_+-][A-Za-z0-9_.+-]*/)*[A-Za-z0-9_+-][A-Za-z0-9_.+-]*" path != null
    && !(builtins.elem "Inputs" (lib.splitString "/" path));
  validTests = tests: tests != [] && unique tests && builtins.all safeTestPath tests;
  regressionRequests = lib.unique (select "regressions" ++ (if focused then experiment.regressions or [] else []));
  classic = builtins.fromJSON (builtins.readFile ../tests/ld64-regressions.json);
  classicRequests = builtins.filter (r: r ? linker && linkers.${r.linker}.kind == "cctools") regressionRequests;
  classicCases = map (r:
    assert builtins.attrNames r == [ "linker" ];
    { id = "ld64-" + r.linker; inherit (r) linker; compiler = "llvm22-clang";
      runner = "ubuntu-24.04"; suite = "classic-ld64";
      discover = false; tests = classic.tests; target = classic.target;
      source = { sourceKey = classic.source; uri = (import ./sources.nix).uri classic.source; inherit (classic) release; inspectVersion = "22"; };
      runtime = linkers.${r.linker}.runtime; linkerDefinition = linkers.${r.linker};
      compilerDefinition = compilers.llvm22-clang; }
  ) classicRequests;
  linkerRegressions = map (r:
    let linker = r.linker; version = linkers.${linker}.version;
        mode = r.suite or "cross18";
        source = if mode == "matching" then suite.matching.${version} // { inspectVersion = version; }
          else { inherit (suite) sourceKey commit release uri; inspectVersion = suite.commonVersion; };
        defaults = suite.tests ++ lib.optionals (mode == "matching" && builtins.elem version suite.matchingAdditionalVersions) suite.matchingAdditional;
        discover = r.discover or false;
        tests = if discover then null else r.tests or defaults;
        baseId = "lit-" + linker + (if mode == "matching" then "-matching" else "");
    in assert linkers.${linker}.kind == "lld";
    assert builtins.elem mode [ "cross18" "matching" ];
    assert builtins.all (k: builtins.elem k [ "linker" "tests" "suite" "discover" ]) (builtins.attrNames r);
    # Focused experiments may select any real upstream test path without editing
    # the permanent qualification catalog. The worker checks file existence.
    assert builtins.isBool discover && (!discover || (focused && !(r ? tests)));
    assert discover || (validTests tests && (focused || builtins.all (t: builtins.elem t defaults) tests));
    {
      id = baseId;
      inherit linker tests discover source mode; runner = "ubuntu-24.04"; suite = "lit";
      project = "lld"; directory = "MachO";
      runtime = linkers.${linker}.runtime; linkerDefinition = linkers.${linker};
    }
  ) (builtins.filter (r: r ? linker && linkers.${r.linker}.kind != "cctools") regressionRequests);
  # Compiler/assembler regression tests need no Apple SDK or selected linker.
  # Configure the selected packaged LLVM release using its original upstream site.
  llvmRegressions = map (r:
    let version = r.llvm; inherit (r) directory;
        project = r.project or "llvm";
        tests = r.tests or null;
    in assert focused && builtins.elem version suite.compilerSiteVersions;
    assert builtins.all (k: builtins.elem k [ "llvm" "project" "directory" "tests" ]) (builtins.attrNames r);
    assert builtins.elem project [ "llvm" "clang" ] && safeTestPath directory;
    assert tests == null || validTests tests;
    {
      id = "lit-" + project + version + "-" + builtins.replaceStrings [ "/" ] [ "-" ] directory;
      suite = "lit"; runner = "ubuntu-24.04";
      inherit project directory tests; discover = tests == null;
      source = suite.matching.${version} // { inspectVersion = version; };
    } // lib.optionalAttrs (project == "clang") {
      compiler = "llvm" + version + "-clang";
      compilerDefinition = compilers.${"llvm" + version + "-clang"};
    }
  ) (builtins.filter (r: r ? llvm) regressionRequests);
  compilerSuites = import ./compiler-suites.nix;
  compilerRequests = lib.unique (select "compilerSuites" ++ (if focused then experiment.compilerSuites or [] else []));
  compilerCases = map (name: let
    s = compilerSuites.${name};
    baselineCompiler = compilers.${s.compiler}.baseline;
    baselineLinker = linkers.${s.linker}.baseline;
    referenceConfig = { inherit (s) sourceKey processor architecture endian directories flags;
      uri = sources.uri s.sourceKey; triple = targets.${s.target};
      compiler = baselineCompiler; linker = baselineLinker; };
  in (builtins.removeAttrs s [ "sourceKey" "inspectVersion" ]) // (toolchain { inherit (s) sdk target compiler linker; }) // {
    id = "compiler-suite-" + name;
    ref = "compiler-suite-apple-" + s.target + "-" + builtins.substring 0 24 (builtins.hashString "sha256" (builtins.toJSON referenceConfig));
    suite = "compiler-suite";
    source = { inherit (s) sourceKey inspectVersion; uri = sources.uri s.sourceKey; };
  }) compilerRequests;
  compilerReferences = distinct (map (c: let
    compiler = compilers.${c.compiler}.baseline;
    linker = linkers.${c.linker}.baseline;
  in c // (toolchain { sdk = "apple"; inherit (c) target; inherit compiler linker; }) // {
    id = c.ref;
  }) compilerCases);
  regressionCases = linkerRegressions ++ llvmRegressions ++ classicCases ++ compilerCases ++ compilerReferences;
  ids = cs: map (c: c.id) cs;
  unique = xs: builtins.length xs == builtins.length (lib.unique xs);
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
  ) (builtins.groupBy (c: c.runner) (cases ++ regressionCases)));
  linuxCases = builtins.filter (c: c.runner == "ubuntu-24.04") (cases ++ regressionCases);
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
assert builtins.all (level: builtins.hasAttr level scenarios) selected;
assert unique requested;
assert builtins.all (r: (r ? linker) != (r ? llvm)) regressionRequests;
assert unique (map (r: if r ? llvm then (r.project or "llvm") + ":" + r.llvm + ":" + r.directory
  else r.linker + ":" + (r.suite or "cross18")) regressionRequests);
assert unique compilerRequests;
assert !focused || (requested != [] || regressionCases != []);
assert unique (ids cases ++ ids regressionCases);
assert builtins.all (c: builtins.any (n: n.id == c.ref) native) cases;
assert builtins.all (c: !(c ? ref) || builtins.any (r: (r.reference or false) && r.id == c.ref) regressionCases) regressionCases;
assert builtins.all (m: builtins.length m.include <= 256) [ linux macos ];
assert builtins.sort builtins.lessThan (builtins.concatMap (s: s.caseIds) shards) == builtins.sort builtins.lessThan (ids cases ++ ids regressionCases);
{ inherit scope selected cases excluded regressionCases shards dependencies;
  experiment = if focused then { inherit (experiment) name hypothesis; } else null;
  inherit linux macos;
  counts = { applications = builtins.length cases; regressions = builtins.length regressionCases; excluded = builtins.length excluded; };
}
