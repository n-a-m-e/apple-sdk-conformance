# Re-plan only the non-review-only incomplete cohorts, retaining both replicas.
{ report, maxLanes ? 8 }:
let
  holds = import ./retry-holds.nix;
  activeHold = r: builtins.any (h: h.active && h.family == r.family && h.lane == r.lane) holds;
  allowed = builtins.filter (r: !r.reviewOnly && !(activeHold r)) report.retry;
  picked = builtins.genList (i: builtins.elemAt allowed i) (if builtins.length allowed > maxLanes then maxLanes else builtins.length allowed);
  lanePlan = r:
    let
      p = import ./assembly-plan.nix { inherit (r) family scope; laneKeys = [ r.lane ]; };
      ids = map (row: r.family + "/" + row.sdk + "/" + row.target + "/" + toString row.replica) p.matrix.include;
      expected = (import ./selected-case-manifest.nix {
        selections = [{ inherit (r) family scope; laneKeys = [ r.lane ]; }];
      }).cases;
      original = builtins.filter (c: builtins.elem c.id ids) report.cases;
      byId = xs: builtins.listToAttrs (map (c: { name = c.id; value = { inherit (c) definitionSha256 executionSha256 scope applicationOrder; }; }) xs);
    in assert builtins.sort builtins.lessThan ids == builtins.sort builtins.lessThan r.caseIds;
       assert builtins.length ids == 2;
       assert byId expected == byId original;
       { inherit (r) family scope lane caseIds;
         laneKeys = builtins.toJSON [ r.lane ];
         count = p.count;
       };
in
assert builtins.isInt maxLanes && maxLanes > 0 && maxLanes <= 16;
{
  matrix.include = map lanePlan picked;
  deferred = builtins.length allowed - builtins.length picked;
  review = builtins.filter (r: r.reviewOnly || activeHold r) report.retry;
  qualification = false;
  automaticExecution = false;
}
