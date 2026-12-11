{ scope ? "smoke" }:
let
  sdks = (import ../sdks.nix).candidates;
  linkers = import ./linkers.nix;
  compilers = import ./compilers.nix;
  apps = import ./apps.nix;
  targets = (import ../minimal-build-profiles.nix).handmade.targets;
  contract = builtins.fromJSON (builtins.readFile ../tests/mandatory.json);
  levels = { smoke = 0; full = 1; experimental = 2; };
  allowed = level: levels.${level} <= levels.${scope};
  cases = builtins.concatMap (app: builtins.concatMap (target:
    builtins.concatMap (sdk: builtins.concatMap (compiler: builtins.concatMap (linker:
      map (alignment:
        let
          a = apps.${app}; s = sdks.${sdk}; l = linkers.${linker}; cc = compilers.${compiler};
          reasons = (if !allowed a.scope || !allowed l.scope || !allowed s.scope || !allowed cc.scope then [ "outside-scope" ] else [])
            ++ (if !(builtins.elem target s.targets) then [ "unsupported-target" ] else [])
            ++ (if !(builtins.elem s.host l.hosts) then [ "unsupported-linker-host" ] else [])
            ++ (if !(builtins.elem s.host cc.hosts) then [ "unsupported-compiler-host" ] else [])
            ++ (if !(builtins.all (c: builtins.elem c s.capabilities) a.capabilities) then [ "missing-fixture-capability" ] else [])
            ++ (if !(builtins.all (c: builtins.elem c s.capabilities) (l.requiredSdkCapabilities or [])) then [ "missing-linker-sdk-capability" ] else [])
            ++ (if alignment == "aligned" && (s.host != "linux" || !a.bundle) then [ "alignment-not-applicable" ] else [])
            ++ (if alignment == "aligned" && !allowed (l.alignmentScope or "full") then [ "outside-alignment-scope" ] else []);
          id = builtins.concatStringsSep "-" [ app target sdk compiler linker alignment ];
          ref = builtins.concatStringsSep "-" [ app target "apple" cc.baseline l.baseline "original" ];
        in { inherit id app target sdk compiler linker alignment reasons ref; reason = if reasons == [] then null else builtins.head reasons;
             triple = targets.${target}; host = s.host;
             runner = if s.host == "linux" then "ubuntu-24.04" else "macos-26";
             identity = l.identity; sdkStage = s.stage; bundle = a.bundle; leaf = a.leaf; reference = s.host == "macos"; selected = reasons == []; }
      ) [ "original" "aligned" ]
    ) (builtins.attrNames linkers)) (builtins.attrNames compilers)) (builtins.attrNames sdks)
  ) (builtins.attrNames targets)) (builtins.attrNames apps);
  selected = builtins.filter (c: c.selected) cases;
  native = builtins.filter (c: c.reference) selected;
  candidates = builtins.filter (c: !c.reference) selected;
  regressionCases = map (linker: { id = "lit-" + linker; inherit linker; runner = "ubuntu-24.04"; suite = "upstream-macho"; }) (builtins.filter (id: linkers.${id}.kind == "lld" && allowed linkers.${id}.scope) (builtins.attrNames linkers));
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
  shards = shard "reference" native ++ shard "candidate" candidates ++ shard "regression" regressionCases;
  matrix = family: { include = builtins.concatMap (s: map (replica: { shard = s.id; inherit replica; inherit (s) runner; }) [ 1 2 ])
    (builtins.filter (s: builtins.match (family + "-.*") s.id != null) shards); };
  mandatory = builtins.concatMap (level: if allowed level then contract.requiredCases.${level} else []) (builtins.attrNames levels);
in
assert builtins.hasAttr scope levels;
assert unique (ids cases ++ ids regressionCases);
assert builtins.all (c: builtins.any (n: n.id == c.ref) native) selected;
assert builtins.all (id: builtins.elem id (ids selected ++ ids regressionCases)) mandatory;
assert builtins.all (m: builtins.length m.include <= 256) [ (matrix "reference") (matrix "candidate") (matrix "regression") ];
assert builtins.sort builtins.lessThan (builtins.concatMap (s: s.caseIds) shards) == builtins.sort builtins.lessThan (ids selected ++ ids regressionCases);
{ schema = 2; inherit scope cases regressionCases shards mandatory;
  references = matrix "reference"; builds = matrix "candidate"; regressions = matrix "regression";
  counts = { considered = builtins.length cases; selected = builtins.length selected; excluded = builtins.length cases - builtins.length selected; regressions = builtins.length regressionCases; };
}
