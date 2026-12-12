# Compare dependency definitions from two revisions, never cached test results.
{ previous, current, plan }:
let
  global = previous.schema != current.schema || previous.shared != current.shared
    || previous.inputs.nixpkgs != current.inputs.nixpkgs;
  changed = key: (previous.derivations.${key} or null) != (current.derivations.${key} or null);
  definitionChanged = family: id:
    (previous.definitions.${family}.${id} or null) != (current.definitions.${family}.${id} or null);
  affected = c:
    global || definitionChanged "linkers" c.linker || changed c.linker
    || (if c ? suite then previous.lit != current.lit else
      definitionChanged "apps" c.app || definitionChanged "sdks" c.sdk
      || definitionChanged "compilers" c.compiler || changed c.compiler
      || changed ("sdk-" + c.sdk + "-" + c.target));
  apps = builtins.filter (c: c.selected) plan.cases;
  nativeHit = map (c: c.id) (builtins.filter (c: c.reference && affected c) apps);
  hit = builtins.filter (c: affected c || builtins.elem c.ref nativeHit) apps;
  ids = map (c: c.id) hit ++ map (c: c.ref) hit;
  selected = builtins.filter (c: builtins.elem c.id ids) apps;
in {
  schema = 1;
  fullRequired = global;
  cases = map (c: { inherit (c) app target sdk compiler linker alignment; }) selected;
  regressions = map (c: { inherit (c) linker tests; suite = c.mode; shards = c.numShards; }) (builtins.filter affected plan.regressionCases);
  changedDerivations = builtins.filter changed (builtins.attrNames current.derivations);
}
