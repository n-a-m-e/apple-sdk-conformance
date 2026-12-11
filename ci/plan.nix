{ scope ? "smoke" }:
let
  sdks = (import ../sdks.nix).candidates;
  linkers = import ./linkers.nix;
  apps = import ./apps.nix;
  targets = (import ../minimal-build-profiles.nix).handmade.targets;
  levels = { smoke = 0; full = 1; experimental = 2; };
  allowed = level: levels.${level} <= levels.${scope};
  cases = builtins.concatMap (app: builtins.concatMap (target:
    builtins.concatMap (sdk: builtins.concatMap (linker:
      map (alignment:
        let
          a = apps.${app}; s = sdks.${sdk}; l = linkers.${linker};
          reason = if !allowed a.scope || !allowed l.scope then "outside-scope"
            else if scope == "smoke" && !(builtins.elem sdk [ "apple" "minidarwin" ]) then "outside-smoke-sdk-set"
            else if !(builtins.elem target s.targets) then "unsupported-target"
            else if !(builtins.elem s.host l.hosts) then "unsupported-host"
            else if l.scope == "experimental" && sdk != "minidarwin" then "experimental-linker-pilot-sdk"
            else if alignment == "aligned" && (s.host != "linux" || !a.bundle) then "alignment-not-applicable"
            else if alignment == "aligned" && scope == "smoke" && linker != "mold-compat" then "outside-smoke-alignment"
            else null;
          id = builtins.concatStringsSep "-" [ app target sdk linker alignment ];
          ref = builtins.concatStringsSep "-" [ app target "apple" l.baseline "original" ];
        in { inherit id app target sdk linker alignment reason ref; triple = targets.${target}; host = s.host;
             runner = if s.host == "linux" then "ubuntu-24.04" else "macos-26";
             identity = l.identity; sdkStage = s.stage; bundle = a.bundle; leaf = a.leaf; reference = s.host == "macos"; selected = reason == null; }
      ) [ "original" "aligned" ]
    ) (builtins.attrNames linkers)) (builtins.attrNames sdks)
  ) (builtins.attrNames targets)) (builtins.attrNames apps);
  selected = builtins.filter (c: c.selected) cases;
  replicas = cs: { include = builtins.concatMap (case: map (replica: case // { inherit replica; }) [ 1 2 ]) cs; };
  native = builtins.filter (c: c.reference) selected;
  candidates = builtins.filter (c: !c.reference) selected;
  regressionCases = map (linker: { id = "lit-" + linker; inherit linker; runner = "ubuntu-24.04"; suite = "upstream-macho"; }) (builtins.filter (id: linkers.${id}.kind == "lld" && allowed linkers.${id}.scope) (builtins.attrNames linkers));
in
assert builtins.hasAttr scope levels;
assert builtins.all (c: builtins.any (n: n.id == c.ref) native) candidates;
assert builtins.length (replicas candidates).include <= 256;
{ schema = 1; inherit scope cases regressionCases; references = replicas native; builds = replicas candidates; regressions = replicas regressionCases; }
