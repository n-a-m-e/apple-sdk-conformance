{ lib, scope ? "smoke", experiment ? import ./experiment.nix }:
let
  inherit (import ./registry.nix { inherit experiment; }) sdks linkers compilers apps;
  focused = scope == "focused";
  profile = (import ../minimal-build-profiles.nix).handmade;
  inherit (profile) targets;
  levels = { smoke = 0; full = 1; experimental = 2; };
  makeCase = { app, target, sdk, compiler, linker }:
  let
    a = apps.${app}; s = sdks.${sdk}; l = linkers.${linker}; cc = compilers.${compiler};
    reasons = (if !(builtins.elem target (a.targets or (builtins.attrNames targets))) then [ "unsupported-fixture-target" ] else [])
      ++ (if !(builtins.elem s.host (a.allowedHosts or [ "linux" "macos" ])) then [ "unsupported-fixture-host" ] else [])
      ++ (if !(builtins.elem sdk (a.allowedSdks or (builtins.attrNames sdks))) then [ "unsupported-fixture-sdk" ] else [])
      ++ (if !(builtins.elem compiler (a.allowedCompilers or (builtins.attrNames compilers))) then [ "unsupported-fixture-compiler" ] else [])
      ++ (if !(builtins.elem linker (a.allowedLinkers or (builtins.attrNames linkers))) then [ "unsupported-fixture-linker" ] else [])
      ++ (if !(builtins.elem target s.targets) then [ "unsupported-target" ] else [])
      ++ (if !(builtins.elem s.host l.hosts) then [ "unsupported-linker-host" ] else [])
      ++ (if !(builtins.elem s.host cc.hosts) then [ "unsupported-compiler-host" ] else []);
    id = builtins.concatStringsSep "-" [ app target sdk compiler linker ];
    ref = builtins.concatStringsSep "-" [ app target "apple" cc.baseline l.baseline ];
  in if reasons != [] then { inherit id app target sdk compiler linker reasons; } else
     { inherit id app target sdk compiler linker ref;
       triple = targets.${target}; host = s.host;
       runner = if s.host == "linux" then "ubuntu-24.04" else "macos-26";
       runtime = l.runtime; bundle = a.bundle; leaf = a.leaf; appDefinition = a; sdkDefinition = s; compilerDefinition = cc; linkerDefinition = l;
       inherit profile;
       products = (if a.kind == "xcode-project" then [] else [ "main.o" ]) ++ [ "executable" "payload.tar" ];
       reference = s.host == "macos"; };
  referenceFor = c: {
    inherit (c) app target;
    sdk = "apple"; compiler = compilers.${c.compiler}.baseline; linker = linkers.${c.linker}.baseline;
  };
  distinct = rows: builtins.attrValues (builtins.listToAttrs (map (c: { name = c.id; value = c; }) rows));
  scenarios = import ./scenarios.nix;
  expand = s:
    let dimensions = {
      app = s.apps; target = s.targets; sdk = s.sdks; linker = s.linkers;
      compiler = s.compilers or [ s.compiler ];
    }; in
    assert (s ? compiler) != (s ? compilers);
    assert builtins.all (k: builtins.elem k [ "apps" "targets" "sdks" "linkers" "compiler" "compilers" ]) (builtins.attrNames s);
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
  candidates = builtins.filter (c: !c.reference) cases;
  suite = import ./lit-suite.nix;
  regressionRequests = lib.unique (select "regressions" ++ (if focused then experiment.regressions or [] else []));
  classic = builtins.fromJSON (builtins.readFile ../tests/ld64-regressions.json);
  classicRequests = builtins.filter (r: (r.linker or "") == "cctools") regressionRequests;
  classicCases = map (r:
    assert builtins.attrNames r == [ "linker" ];
    { id = "ld64-cctools"; linker = "cctools"; compiler = "llvm22-clang";
      runner = "ubuntu-24.04"; suite = "classic-ld64";
      discover = false; tests = classic.tests; target = classic.target;
      source = { sourceKey = classic.source; uri = (import ./sources.nix).uri classic.source; inherit (classic) release; inspectVersion = "22"; };
      runtime = linkers.cctools.runtime; }
  ) classicRequests;
  linkerRegressions = builtins.concatMap (r:
    let linker = r.linker; version = linkers.${linker}.version;
        mode = r.suite or "cross18";
        source = if mode == "matching" then suite.matching.${version} // { inspectVersion = version; }
          else { inherit (suite) sourceKey commit release uri; inspectVersion = suite.commonVersion; };
        defaults = suite.tests ++ lib.optionals (mode == "matching" && builtins.elem version [ "22" "23" ]) suite.matchingAdditional;
        discover = r.discover or false;
        tests = if discover then null else r.tests or defaults;
        partitions = r.partitions or 1;
        baseId = "lit-" + linker + (if mode == "matching" then "-matching" else "");
    in assert linkers.${linker}.kind == "lld";
    assert builtins.elem mode [ "cross18" "matching" ];
    assert builtins.all (k: builtins.elem k [ "linker" "tests" "suite" "discover" "partitions" ]) (builtins.attrNames r);
    # Focused experiments may select any real upstream test path without editing
    # the permanent qualification catalog. The worker checks file existence.
    assert builtins.isBool discover && (!discover || (focused && !(r ? tests)));
    assert builtins.isInt partitions && partitions >= 1 && partitions <= 16;
    assert partitions == 1 || (discover && mode == "matching");
    assert discover || (tests != [] && unique tests && builtins.all (t:
      builtins.match "([A-Za-z0-9_+-][A-Za-z0-9_.+-]*/)*[A-Za-z0-9_+-][A-Za-z0-9_.+-]*[.](s|yaml|ll|test|objtxt)" t != null
      && !(builtins.elem "Inputs" (builtins.filter builtins.isString (builtins.split "/" t)))
      && (focused || builtins.elem t defaults)) tests);
    builtins.genList (i: {
      id = baseId + (if partitions == 1 then "" else "-part-" + toString (i + 1));
      inherit linker tests discover source mode; runner = "ubuntu-24.04"; suite = "upstream-macho";
      runtime = linkers.${linker}.runtime; linkerDefinition = linkers.${linker};
    } // lib.optionalAttrs (partitions > 1) {
      litPartition = { group = baseId; index = i + 1; count = partitions; };
    }) partitions
  ) (builtins.filter (r: r ? linker && r.linker != "cctools") regressionRequests);
  # Compiler/assembler regression tests need no Apple SDK or selected linker.
  # Start with the packaged LLVM 22 control and original upstream site.
  llvmRegressions = map (r:
    let version = r.llvm; inherit (r) directory;
        project = r.project or "llvm";
        tests = r.tests or null;
    in assert focused && version == "22";
    assert builtins.all (k: builtins.elem k [ "llvm" "project" "directory" "tests" ]) (builtins.attrNames r);
    assert (project == "llvm" && builtins.elem directory [ "MC/MachO" "CodeGen/AArch64" "CodeGen/X86" ])
      || (project == "clang" && builtins.elem directory [ "CodeGen" "CodeGenObjC" "Driver" ] && tests != null);
    assert tests == null || (tests != [] && unique tests && builtins.all (t:
      builtins.match "[A-Za-z0-9_+.-]+[.](ll|c|m)" t != null) tests);
    {
      id = "lit-" + project + version + "-" + builtins.replaceStrings [ "/" ] [ "-" ] directory;
      suite = "upstream-llvm"; runner = "ubuntu-24.04";
      inherit project directory tests; discover = tests == null;
      source = suite.matching.${version} // { inspectVersion = version; };
    }
  ) (builtins.filter (r: r ? llvm) regressionRequests);
  compilerSuites = import ./compiler-suites.nix;
  compilerRequests = lib.unique (select "compilerSuites" ++ (if focused then experiment.compilerSuites or [] else []));
  compilerCases = map (name: let s = compilerSuites.${name}; in s // {
    id = "compiler-suite-" + name;
    ref = "compiler-suite-apple-" + s.target + "-" + builtins.substring 0 24 (builtins.hashString "sha256" (builtins.toJSON { inherit (s) directories flags; }));
    suite = "compiler-suite";
    runner = "ubuntu-24.04"; discover = true; reference = false;
    tests = null;
    source = { inherit (s) sourceKey uri inspectVersion; };
    inherit (linkers.${s.linker}) runtime;
    linkerDefinition = linkers.${s.linker};
  }) compilerRequests;
  compilerReferences = distinct (map (c: c // {
    id = c.ref; reference = true; runner = "macos-26";
    sdk = "apple"; compiler = "apple-clang"; linker = "apple-modern";
    runtime = {}; linkerDefinition = linkers.apple-modern;
  }) compilerCases);
  regressionCases = linkerRegressions ++ llvmRegressions ++ classicCases ++ compilerCases ++ compilerReferences;
  ids = cs: map (c: c.id) cs;
  unique = xs: builtins.length xs == builtins.length (lib.unique xs);
  # Up to 64 shards for each runner label, two jobs per shard. Matrices carry
  # only shard coordinates; workers read full definitions from the archived plan.
  shard = family: cs: lib.concatLists (lib.mapAttrsToList (runner: rows:
    let n = builtins.length rows;
        size = builtins.div (n + 63) 64;
    in builtins.genList (i: {
      id = family + "-" + runner + "-" + toString i;
      inherit runner;
      caseIds = ids (lib.sublist (i * size) size rows);
    }) (builtins.div (n + size - 1) size)
  ) (builtins.groupBy (c: c.runner) cs));
  shards = shard "reference" native
    ++ shard "candidate" candidates
    ++ shard "regression" regressionCases;
  dependencies = lib.unique ([ "verify-tools" ] ++ (builtins.concatMap (c: [ c.compiler c.linker (if c.appDefinition.kind == "xcode-project" then "isim-distribution" else "sdk-" + c.sdk + "-" + c.target) ]) candidates)
      ++ lib.optional (builtins.any (c: c.appDefinition.swift or false) candidates) "isim-swift"
      ++ map (c: "source-" + c.appDefinition.sourceKey) (builtins.filter (c: c.appDefinition ? sourceKey) candidates)
      ++ map (c: "source-" + c.source.sourceKey) regressionCases
      ++ map (c: "source-" + c.litSourceKey) compilerCases
      ++ map (c: c.linker) (builtins.filter (c: c ? linker && !(c.reference or false)) regressionCases)
      ++ (if candidates == [] && regressionCases == [] then [] else [ "worker-tools" ])
      ++ map (c: "lit-llvm-" + c.source.inspectVersion) regressionCases
      ++ (if classicCases == [] then [] else [ "llvm22-clang" "classic-test-tools" ])
      ++ builtins.concatMap (c: [ c.compiler ("sdk-" + c.sdk + "-" + c.target) "compiler-suite-tools" ]) compilerCases
      ++ builtins.concatMap (c: let v = c.source.inspectVersion; in
        [ ("lld-site-llvm-dev-" + v) ("lld-site-tblgen-" + v) ("lld-site-shell-" + v) ]) linkerRegressions
      ++ builtins.concatMap (c: let v = c.source.inspectVersion; in
        [ ("lld-site-llvm-dev-" + v) ("lld-site-tblgen-" + v) (c.project + "-site-shell-" + v) ]
        ++ lib.optional (c.project == "clang") ("llvm" + v + "-clang")) llvmRegressions);
  matrix = family: { include = builtins.concatMap (s: map (replica: { shard = s.id; inherit replica; inherit (s) runner; }) [ 1 2 ])
    (builtins.filter (s: builtins.match (family + "-.*") s.id != null) shards); };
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
assert builtins.all (m: builtins.length m.include <= 256) [ (matrix "reference") (matrix "candidate") (matrix "regression") ];
assert builtins.sort builtins.lessThan (builtins.concatMap (s: s.caseIds) shards) == builtins.sort builtins.lessThan (ids cases ++ ids regressionCases);
{ inherit scope selected cases excluded regressionCases shards dependencies;
  experiment = if focused then { inherit (experiment) name hypothesis; } else null;
  references = matrix "reference"; candidates = matrix "candidate"; regressions = matrix "regression";
  counts = { applications = builtins.length cases; regressions = builtins.length regressionCases; excluded = builtins.length excluded; };
}
