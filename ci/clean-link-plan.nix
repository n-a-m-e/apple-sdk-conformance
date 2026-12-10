# Common clean build routes. A single assembly pass can feed both linkers,
# but candidate objects from different replicas must never be shared.
{ scope ? "both" }:
let
  refs = (import ./reference-evidence.nix).handmade-c;
  targets = builtins.attrValues (import ../minimal-build-profiles.nix).handmade.targets;
  routes = {
    classic = { prefix = "clean-classic"; referenceRoute = "classic"; firstRoute = "classic"; };
    modern = { prefix = "clean-modern"; referenceRoute = "default"; firstRoute = "classic"; };
  };
  names = if scope == "both" then builtins.attrNames routes else if builtins.hasAttr scope routes then [ scope ] else throw "Unknown clean scope";
  comparisons = map (route: routes.${route} // { inherit route; targets = builtins.concatStringsSep " " targets; }) names;
  builds = builtins.concatLists (map (c: builtins.concatLists (map (target: map (replica: c // { inherit target replica; }) [ 1 2 ]) targets)) comparisons);
in
assert builtins.length targets == 2;
assert builtins.length builds == 4 * builtins.length names;
{
  inherit scope;
  nativeRun = refs.native.run;
  openRun = refs.sharedOpen.run;
  matrix.include = builds;
  compare.include = comparisons;
}
