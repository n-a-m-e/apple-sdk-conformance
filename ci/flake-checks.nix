# Native flake checks only evaluate declarative contracts; no SDK builds.
{ pkgs }:
let
  cases = import ./case-manifest.nix;
  profiles = import ./qualification-profiles.nix;
  sources = (import ./dashboard-sources.nix).sources;
  runs = import ./qualification-runs.nix;
  unique = xs: builtins.length xs == builtins.length (builtins.attrNames (builtins.listToAttrs (map (x: { name = x; value = true; }) xs)));
  check = name: condition: assert condition; pkgs.runCommand name {} "touch $out";
in {
  case-catalogue = check "case-catalogue" (cases.total == builtins.length cases.cases && unique (map (r: r.id) cases.cases));
  evidence-registry = check "evidence-registry" (unique (map (r: r.id) sources) && unique (map (r: r.id) runs));
  qualification-contracts = check "qualification-contracts" (profiles.contracts.full-clean-classic.requiredRows == 45 && !(profiles.qualification));
  capability-gate = check "capability-gate" (!( (import ./capability-plan.nix {}).eligible ));
}
