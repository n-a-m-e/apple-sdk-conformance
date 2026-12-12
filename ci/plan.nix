{ scope ? "smoke", experiment ? import ./experiment.nix }:
let
  inherit (import ./registry.nix { inherit experiment; }) sdks linkers compilers apps;
  focused = scope == "focused";
  cacheBackend = if focused then experiment.cacheBackend or "none" else "none";
  cacheProof = if focused then experiment.cacheProof or false else false;
  targets = (import ../minimal-build-profiles.nix).handmade.targets;
  contract = builtins.fromJSON (builtins.readFile ../tests/mandatory.json);
  levels = { smoke = 0; full = 1; experimental = 2; };
  allowed = level: focused || levels.${level} <= levels.${scope};
  makeCase = { app, target, sdk, compiler, linker, alignment ? "original" }:
    assert builtins.elem alignment [ "original" "aligned" ];
  let
    a = apps.${app}; s = sdks.${sdk}; l = linkers.${linker}; cc = compilers.${compiler};
    reasons = (if !focused && ((s.focusedOnly or false) || (l.focusedOnly or false) || (cc.focusedOnly or false)) then [ "experiment-only-variant" ] else [])
      ++ (if !allowed a.scope || !allowed l.scope || !allowed s.scope || !allowed cc.scope then [ "outside-scope" ] else [])
      ++ (if !(builtins.elem target (a.targets or (builtins.attrNames targets))) then [ "unsupported-fixture-target" ] else [])
      ++ (if !(builtins.elem s.host (a.allowedHosts or [ "linux" "macos" ])) then [ "unsupported-fixture-host" ] else [])
      ++ (if !(builtins.elem linker (a.allowedLinkers or (builtins.attrNames linkers))) then [ "unsupported-fixture-linker" ] else [])
      ++ (if !(builtins.elem target s.targets) then [ "unsupported-target" ] else [])
      ++ (if !(builtins.elem s.host l.hosts) then [ "unsupported-linker-host" ] else [])
      ++ (if !(builtins.elem (l.variantOf or linker) (s.allowedLinkers or (builtins.attrNames linkers))) then [ "unsupported-sdk-linker-route" ] else [])
      ++ (if !(builtins.elem s.host cc.hosts) then [ "unsupported-compiler-host" ] else [])
      ++ (if !(builtins.all (c: builtins.elem c s.capabilities) a.capabilities) then [ "missing-fixture-capability" ] else [])
      ++ (if !(builtins.all (c: builtins.elem c s.capabilities) (l.requiredSdkCapabilities or [])) then [ "missing-linker-sdk-capability" ] else [])
      ++ (if alignment == "aligned" && (s.host != "linux" || !a.bundle || !(s.alignmentSupported or true)) then [ "alignment-not-applicable" ] else [])
      ++ (if alignment == "aligned" && !allowed (l.alignmentScope or "full") then [ "outside-alignment-scope" ] else []);
    id = builtins.concatStringsSep "-" [ app target sdk compiler linker alignment ];
    ref = builtins.concatStringsSep "-" [ app target "apple" cc.baseline l.baseline "original" ];
  in if reasons != [] then throw ("Invalid case " + id + ": " + builtins.concatStringsSep ", " reasons) else
     { inherit id app target sdk compiler linker alignment ref;
       triple = targets.${target}; host = s.host;
       runner = if s.host == "linux" then "ubuntu-24.04" else "macos-26";
       identity = l.identity; sdkStage = s.stage; patched = builtins.any (d: d ? variantOf || d.patches != [] || d.upstreamPatches != []) [ s l cc ]; runtime = l.runtime; compatibility = l.compatibility; bundle = a.bundle; leaf = a.leaf; appDefinition = a; reference = s.host == "macos"; };
  key = c: builtins.concatStringsSep "-" [ c.app c.target c.sdk c.compiler c.linker (c.alignment or "original") ];
  referenceFor = c: {
    inherit (c) app target;
    sdk = "apple"; compiler = compilers.${c.compiler}.baseline; linker = linkers.${c.linker}.baseline; alignment = "original";
  };
  distinct = rows: builtins.attrValues (builtins.listToAttrs (map (c: { name = c.id; value = c; }) rows));
  scenarios = import ./scenarios.nix;
  expand = s: builtins.concatMap (app: builtins.concatMap (target:
    builtins.concatMap (sdk: map (linker: { inherit app target sdk linker; inherit (s) compiler; }) s.linkers) s.sdks
  ) s.targets) s.apps;
  routine = builtins.concatMap (level: if allowed level then builtins.concatMap expand scenarios.${level} else []) [ "smoke" "full" "experimental" ];
  requestedRows = map makeCase (if focused then experiment.cases or [] else routine);
  requested = map (c: c.id) requestedRows;
  cases = distinct (requestedRows ++ map (c: makeCase (referenceFor c)) requestedRows);
  wanted = map (c: c.id) cases;
  native = builtins.filter (c: c.reference) cases;
  candidates = builtins.filter (c: !c.reference) cases;
  suite = import ./lit-suite.nix;
  regressionScenarios = import ./regression-scenarios.nix;
  regressionRequests = if focused then map (r: if builtins.isString r then { linker = r; } else r) (experiment.regressions or [])
    else builtins.concatMap (level: if allowed level then regressionScenarios.${level} else []) [ "smoke" "full" "experimental" ];
  linkerRegressions = map (r:
    let linker = r.linker; version = linkers.${linker}.version;
        mode = r.suite or "cross18";
        source = if mode == "matching" then suite.matching.${version} // { tests = suite.tests ++ suite.matchingAdditional; inspectVersion = version; }
          else { inherit (suite) commit release tests uri; inspectVersion = suite.commonVersion; };
        configuration = r.configuration or "standalone";
        discover = r.discover or false;
        tests = if discover then null else r.tests or source.tests; numShards = r.shards or 1;
    in assert linkers.${linker}.kind == "lld";
    assert builtins.elem mode [ "cross18" "matching" ];
    assert builtins.all (k: builtins.elem k [ "linker" "tests" "shards" "suite" "discover" "configuration" ]) (builtins.attrNames r);
    # Focused experiments may select any real upstream test path without editing
    # the permanent qualification catalog. The worker checks file existence.
    assert builtins.elem configuration [ "standalone" "upstream" ];
    # Native upstream configuration changes LLD test environment semantics.
    # Qualify it separately against the matching unmodified control first.
    assert configuration != "upstream" || (focused && mode == "matching" && linker == "llvm22-upstream");
    assert builtins.isBool discover && (!discover || (focused && !(r ? tests)));
    assert discover || (tests != [] && unique tests && builtins.all (t:
      builtins.match "([A-Za-z0-9_+-][A-Za-z0-9_.+-]*/)*[A-Za-z0-9_+-][A-Za-z0-9_.+-]*[.](s|yaml|ll|test|objtxt)" t != null
      && !(builtins.elem "Inputs" (builtins.filter builtins.isString (builtins.split "/" t)))
      && (focused || builtins.elem t source.tests)) tests);
    assert builtins.isInt numShards && numShards >= 1 && numShards <= (if discover then 64 else builtins.length tests);
    { id = "lit-" + linker + (if mode == "matching" then "-matching" else ""); inherit linker tests discover numShards source mode configuration; runner = "ubuntu-24.04"; suite = "upstream-macho";
      runtime = linkers.${linker}.runtime; compatibility = linkers.${linker}.compatibility; }
  ) regressionRequests;
  compilerSuites = import ./compiler-suites.nix;
  compilerRequests = if focused then experiment.compilerSuites or [] else [];
  compilerCases = map (name: let s = compilerSuites.${name}; in s // {
    id = "compiler-suite-" + name;
    suite = "compiler-suite"; configuration = "build-only";
    runner = "ubuntu-24.04"; discover = true; numShards = 1;
    tests = null;
    source = { inherit (s) uri inspectVersion; };
    toolchain = "cmake-toolchain-" + name;
    inherit (linkers.${s.linker}) runtime compatibility;
  }) compilerRequests;
  regressionCases = linkerRegressions ++ compilerCases;
  ids = cs: map (c: c.id) cs;
  unique = xs: builtins.length xs == builtins.length (builtins.attrNames (builtins.listToAttrs (map (x: { name = x; value = true; }) xs)));
  # Up to 64 shards for each runner label, two jobs per shard. Matrices carry
  # only shard coordinates; workers read full definitions from the archived plan.
  shard = family: cs:
    let
      groups = builtins.groupBy (c: c.runner) cs;
      runners = builtins.attrNames groups;
      byRunner = runner:
        let rows = groups.${runner}; n = builtins.length rows;
            size = builtins.div (n + 63) 64;
            count = builtins.div (n + size - 1) size;
        in builtins.genList (i: {
          id = family + "-" + runner + "-" + toString i;
          inherit runner;
          caseIds = ids (builtins.filter (x: x != null) (builtins.genList (j:
            let k = i * size + j; in if k < n then builtins.elemAt rows k else null) size));
        }) count;
      groupsOut = builtins.concatMap byRunner runners;
    in groupsOut;
  shards = shard "reference" native
    ++ shard "candidate-original" (builtins.filter (c: c.alignment == "original") candidates)
    ++ shard "candidate-aligned" (builtins.filter (c: c.alignment == "aligned") candidates)
    ++ shard "regression" regressionCases;
  dependencies = builtins.attrNames (builtins.listToAttrs (map (id: { name = id; value = true; })
    ((builtins.concatMap (c: [ c.compiler c.linker ] ++ map (stage: "sdk-" + c.sdk + "-" + c.target + "-" + stage) [ "original" "compiled" "linked" ]) candidates)
      ++ map (c: c.linker) regressionCases
      ++ (if candidates == [] && regressionCases == [] then [] else [ "inspection-llvm" "worker-tools" ])
      ++ map (c: "lit-llvm-" + c.source.inspectVersion) regressionCases
      ++ builtins.concatMap (c: [ c.compiler ("sdk-" + c.sdk + "-" + c.target + "-linked") "compiler-suite-tools" c.toolchain ]) compilerCases
      ++ (if builtins.any (c: c.configuration == "upstream") linkerRegressions then [ "lld-site-llvm-dev" "lld-site-tblgen" ] else []))));
  matrix = family: { include = builtins.concatMap (s: map (replica: { shard = s.id; inherit replica; inherit (s) runner; }) [ 1 2 ])
    (builtins.filter (s: builtins.match (family + "-.*") s.id != null) shards); };
  comparisons = if focused then map (pair: { candidate = key pair.candidate; control = key pair.control; }) (experiment.comparisons or []) else [];
  mandatory = if focused then wanted ++ ids regressionCases else builtins.concatMap (level: if allowed level then contract.requiredCases.${level} else []) (builtins.attrNames levels);
in
assert builtins.hasAttr scope levels || (focused && experiment != null);
assert builtins.elem cacheBackend [ "hestia-matrix" "none" ];
assert builtins.isBool cacheProof && (!cacheProof || (cacheBackend == "hestia-matrix" && dependencies != []));
assert unique requested;
assert unique (map (r: r.linker + ":" + (r.suite or "cross18")) regressionRequests);
assert unique compilerRequests;
assert !focused || (requested != [] || regressionCases != []);
assert !focused || builtins.all (family: builtins.all (name: builtins.any (c: (c.${family} or null) == name) (cases ++ regressionCases)) (builtins.attrNames ((experiment.variants or {}).${if family == "sdk" then "sdks" else family + "s"} or {}))) [ "sdk" "compiler" "linker" ];
assert builtins.all (pair: pair.candidate != pair.control && builtins.elem pair.candidate (ids candidates) && builtins.elem pair.control (ids candidates)) comparisons;
assert unique (map (pair: pair.candidate + ":" + pair.control) comparisons);
assert unique (ids cases ++ ids regressionCases);
assert builtins.all (c: builtins.any (n: n.id == c.ref) native) cases;
assert builtins.all (id: builtins.elem id (ids cases ++ ids regressionCases)) mandatory;
assert builtins.all (m: builtins.length m.include <= 256) [ (matrix "reference") (matrix "candidate-original") (matrix "candidate-aligned") (matrix "regression") ];
assert builtins.sort builtins.lessThan (builtins.concatMap (s: s.caseIds) shards) == builtins.sort builtins.lessThan (ids cases ++ ids regressionCases);
{ schema = 3; inherit scope cases regressionCases shards mandatory comparisons cacheBackend cacheProof dependencies;
  experiment = if focused then { inherit (experiment) name hypothesis; } else null;
  references = matrix "reference"; original = matrix "candidate-original"; aligned = matrix "candidate-aligned"; regressions = matrix "regression";
  counts = { applications = builtins.length cases; regressions = builtins.length regressionCases; };
}
