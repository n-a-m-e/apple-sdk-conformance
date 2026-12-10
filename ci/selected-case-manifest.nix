# Use the authoritative planner for the requested execution scope, then join
# the canonical case identity. This does not request or qualify a build.
{ selections }:
let
  manifest = import ./case-manifest.nix;
  fromPlan = selection:
    let rows = (import ./assembly-plan.nix {
      inherit (selection) family scope;
      laneKeys = selection.laneKeys or [];
      allowSharding = selection.family != "minimal";
    }).matrix.include;
    in map (r: selection.family + "/" + r.sdk + "/" + r.target + "/" + toString r.replica) rows;
  ids = builtins.concatLists (map fromPlan selections);
  cases = builtins.filter (r: builtins.elem r.id ids) manifest.cases;
in
assert builtins.length cases == builtins.length ids;
{ inherit cases selections; total = builtins.length cases; }
