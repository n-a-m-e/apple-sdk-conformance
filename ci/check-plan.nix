let
  plan = scope: import ./plan.nix { inherit scope; };
  scopes = [ "smoke" "full" "experimental" ];
  ids = p: map (c: c.id) (builtins.filter (c: c.selected) p.cases) ++ map (c: c.id) p.regressionCases;
  subset = a: b: builtins.all (id: builtins.elem id (ids b)) (ids a);
  # Exercise the exact same planner on all profiles; no package or application builds.
in
assert subset (plan "smoke") (plan "full");
assert subset (plan "full") (plan "experimental");
assert builtins.all (s: let p = plan s; in
  builtins.all (m: builtins.length m.include <= 256) [ p.references p.builds p.regressions ]
  && builtins.all (id: builtins.elem id (ids p)) p.mandatory
  && builtins.all (shard: builtins.length shard.caseIds > 0) p.shards
  && builtins.all (c: c.selected == (c.reasons == [])) p.cases
) scopes;
{ schema = 2; scopes = map (s: { scope = s; inherit (plan s) counts; }) scopes; }
