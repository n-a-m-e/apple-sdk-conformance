# Adoption cases use the original immutable historical reports.
# Replay is a comparator regression test, not fresh build qualification.
{ scope ? "verified" }:
let
  classic = (import ./classic-recovery.nix).experiments;
  cases = {
    scalino-arm = { mode = "exact"; expected = 4; verifiedRun = "48660494407"; artifact = "fresh-cctools-adoption-report"; };
    zig-history = { mode = "exact"; expected = 6; verifiedRun = "48663680744"; artifact = "fresh-cctools-zig-adoption-report"; };
    ravynos = { mode = "all-rows"; expected = null; verifiedRun = "48665038742"; artifact = "remaining-classic-adoption-report"; };
    isim-device = { mode = "all-rows"; expected = null; verifiedRun = null; artifact = "remaining-classic-adoption-report"; };
  };
  ids = if scope == "verified" then builtins.filter (id: cases.${id}.verifiedRun != null) (builtins.attrNames cases)
    else if builtins.hasAttr scope cases then [ scope ] else throw "Unknown adoption cohort";
  rows = map (id: cases.${id} // { inherit id; baseline = classic.${id}.historicalRun; }) ids;
in {
  matrix.include = rows;
  inherit scope;
}
