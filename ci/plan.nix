{ scope ? "smoke", experiment ? import ./experiment.nix }:
let
  inherit (import ./registry.nix { inherit experiment; }) sdks linkers compilers apps;
  focused = scope == "focused";
  cacheBackend = if focused then experiment.cacheBackend or "store" else "store";
  targets = (import ../minimal-build-profiles.nix).handmade.targets;
  contract = builtins.fromJSON (builtins.readFile ../tests/mandatory.json);
  levels = { smoke = 0; full = 1; experimental = 2; };
  allowed = level: focused || levels.${level} <= levels.${scope};
  activeIds = defs: builtins.filter (id: focused || !(defs.${id}.focusedOnly or false)) (builtins.attrNames defs);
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
  in { inherit id app target sdk compiler linker alignment reasons ref; reason = if reasons == [] then null else builtins.head reasons;
       triple = targets.${target}; host = s.host;
       runner = if s.host == "linux" then "ubuntu-24.04" else "macos-26";
       identity = l.identity; sdkStage = s.stage; patched = s ? variantOf || l ? variantOf || cc ? variantOf; runtime = l.runtime; compatibility = l.compatibility; bundle = a.bundle; leaf = a.leaf; appDefinition = a; reference = s.host == "macos"; selected = reasons == []; };
  key = c: builtins.concatStringsSep "-" [ c.app c.target c.sdk c.compiler c.linker (c.alignment or "original") ];
  referenceFor = c: {
    inherit (c) app target;
    sdk = "apple"; compiler = compilers.${c.compiler}.baseline; linker = linkers.${c.linker}.baseline; alignment = "original";
  };
  distinct = rows: builtins.attrValues (builtins.listToAttrs (map (c: { name = c.id; value = c; }) rows));
  requestedRows = if focused then map makeCase (experiment.cases or []) else [];
  requested = map (c: c.id) requestedRows;
  wanted = builtins.attrNames (builtins.listToAttrs (map (id: { name = id; value = true; }) (requested ++ map (c: c.ref) requestedRows)));
  cases = if focused then distinct (requestedRows ++ map (c: makeCase (referenceFor c)) requestedRows)
    else builtins.concatMap (app: builtins.concatMap (target:
      builtins.concatMap (sdk: builtins.concatMap (compiler: builtins.concatMap (linker:
        map (alignment: makeCase { inherit app target sdk compiler linker alignment; }) [ "original" "aligned" ]
      ) (activeIds linkers)) (activeIds compilers)) (activeIds sdks)
    ) (builtins.attrNames targets)) (builtins.attrNames apps);
  selected = builtins.filter (c: c.selected) cases;
  native = builtins.filter (c: c.reference) selected;
  candidates = builtins.filter (c: !c.reference) selected;
  suite = builtins.fromJSON (builtins.readFile ../tests/upstream-macho/suite.json);
  matchingVersions = builtins.filter (v: allowed linkers.${"llvm" + v}.scope) (builtins.attrNames suite.matching);
  regressionRequests = if focused then map (r: if builtins.isString r then { linker = r; } else r) (experiment.regressions or [])
    else (map (linker: { inherit linker; }) (builtins.filter (id: linkers.${id}.kind == "lld" && allowed linkers.${id}.scope && !(linkers.${id}.focusedOnly or false)) (builtins.attrNames linkers)))
      ++ builtins.concatMap (v: map (linker: { inherit linker; suite = "matching"; }) [ ("llvm" + v) ("llvm" + v + "-upstream") ]) matchingVersions;
  regressionCases = map (r:
    let linker = r.linker; version = linkers.${linker}.version;
        mode = r.suite or "cross18";
        source = if mode == "matching" then suite.matching.${version} // { tests = suite.tests ++ suite.matchingAdditional; inherit (suite) support; inspectVersion = version; }
          else { inherit (suite) commit release tests support; inspectVersion = "18"; };
        tests = r.tests or source.tests; numShards = r.shards or 1;
    in assert linkers.${linker}.kind == "lld";
    assert builtins.elem mode [ "cross18" "matching" ];
    assert builtins.all (k: builtins.elem k [ "linker" "tests" "shards" "suite" ]) (builtins.attrNames r);
    assert tests != [] && unique tests && builtins.all (t: builtins.elem t source.tests) tests;
    assert builtins.isInt numShards && numShards >= 1 && numShards <= builtins.length tests;
    { id = "lit-" + linker + (if mode == "matching" then "-matching" else ""); inherit linker tests numShards source mode; runner = "ubuntu-24.04"; suite = "upstream-macho";
      runtime = linkers.${linker}.runtime; compatibility = linkers.${linker}.compatibility; }
  ) regressionRequests;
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
    ((builtins.concatMap (c: [ c.compiler c.linker ("sdk-" + c.sdk + "-" + c.target) ]) candidates)
      ++ map (c: c.linker) regressionCases
      ++ (if candidates == [] && regressionCases == [] then [] else [ "inspection-llvm" "worker-tools" ])
      ++ map (c: "lit-tools-" + c.source.inspectVersion) regressionCases)));
  matrix = family: { include = builtins.concatMap (s: map (replica: { shard = s.id; inherit replica; inherit (s) runner; }) [ 1 2 ])
    (builtins.filter (s: builtins.match (family + "-.*") s.id != null) shards); };
  comparisons = if focused then map (pair: { candidate = key pair.candidate; control = key pair.control; }) (experiment.comparisons or []) else [];
  mandatory = if focused then wanted ++ ids regressionCases else builtins.concatMap (level: if allowed level then contract.requiredCases.${level} else []) (builtins.attrNames levels);
in
assert builtins.hasAttr scope levels || (focused && experiment != null);
assert builtins.elem cacheBackend [ "store" "hestia" "hestia-matrix" "none" ];
assert !focused || ((requested != [] || (experiment.regressions or []) != []) && unique requested && builtins.all (c: c.selected) cases && unique (map (r: r.linker + ":" + (r.suite or "cross18")) regressionRequests));
assert !focused || builtins.all (family: builtins.all (name: builtins.any (c: (c.${family} or null) == name) (selected ++ regressionCases)) (builtins.attrNames ((experiment.variants or {}).${if family == "sdk" then "sdks" else family + "s"} or {}))) [ "sdk" "compiler" "linker" ];
assert builtins.all (pair: pair.candidate != pair.control && builtins.elem pair.candidate (ids candidates) && builtins.elem pair.control (ids candidates)) comparisons;
assert unique (map (pair: pair.candidate + ":" + pair.control) comparisons);
assert unique (ids cases ++ ids regressionCases);
assert builtins.all (c: builtins.any (n: n.id == c.ref) native) selected;
assert builtins.all (id: builtins.elem id (ids selected ++ ids regressionCases)) mandatory;
assert builtins.all (m: builtins.length m.include <= 256) [ (matrix "reference") (matrix "candidate-original") (matrix "candidate-aligned") (matrix "regression") ];
assert builtins.sort builtins.lessThan (builtins.concatMap (s: s.caseIds) shards) == builtins.sort builtins.lessThan (ids selected ++ ids regressionCases);
{ schema = 2; inherit scope cases regressionCases shards mandatory comparisons cacheBackend dependencies;
  experiment = if focused then { inherit (experiment) name hypothesis; } else null;
  references = matrix "reference"; builds = matrix "candidate"; original = matrix "candidate-original"; aligned = matrix "candidate-aligned"; regressions = matrix "regression";
  counts = { considered = builtins.length cases; selected = builtins.length selected; excluded = builtins.length cases - builtins.length selected; regressions = builtins.length regressionCases; };
}
