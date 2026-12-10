# Canonical execution case inventory, derived from existing planners.
# A case is a scheduled build job, not an SDK or a successful payload test.
let
  assembly = family: scope: (import ./assembly-plan.nix {
    inherit family scope;
    allowSharding = family != "minimal";
  }).matrix.include;
  plans = [
    { family = "research"; scope = "all"; rows = assembly "research" "all"; }
    { family = "retarget"; scope = "all"; rows = assembly "retarget" "all"; }
    { family = "minimal"; scope = "all"; rows = assembly "minimal" "all"; }
    { family = "minimal"; scope = "isim-device"; rows = assembly "minimal" "isim-device"; }
    { family = "linker"; scope = "all"; rows = (import ./alternative-plan.nix { scope = "all"; }).matrix.include; }
    { family = "clean-link"; scope = "both"; rows = (import ./clean-link-plan.nix { scope = "both"; }).matrix.include; }
  ];
  caseFor = p: r:
    let subject = if p.family == "linker" then r.tool.id else if p.family == "clean-link" then r.route else r.sdk;
        cohort = p.family + "/" + subject + "/" + r.target;
    in {
      inherit (p) family scope;
      inherit subject cohort;
      inherit (r) target replica;
      id = cohort + "/" + toString r.replica;
      definitionSha256 = builtins.hashString "sha256" (builtins.toJSON r);
      contract = if r.target == "none" then "audit-only" else "independent-build-job";
    };
  cases = builtins.concatLists (map (p: map (caseFor p) p.rows) plans);
  groups = builtins.groupBy (r: r.cohort) cases;
  counts = map (p: { inherit (p) family scope; jobs = builtins.length p.rows; }) plans;
  ids = map (r: r.id) cases;
  unique = builtins.length ids == builtins.length (builtins.attrNames (builtins.listToAttrs (map (id: { name = id; value = true; }) ids)));
in
assert unique;
assert builtins.all (g: (builtins.head g).target == "none" || builtins.sort builtins.lessThan (map (r: r.replica) g) == [ 1 2 ]) (builtins.attrValues groups);
{
  schemaVersion = 1;
  meaning = "Planned build jobs only; not evidence of execution, reproducibility or Apple equality.";
  inherit cases counts;
  total = builtins.length cases;
  cohorts = builtins.length (builtins.attrNames groups);
}
