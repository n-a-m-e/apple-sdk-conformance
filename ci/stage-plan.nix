# Stage views derived from existing planners, not a parallel test catalogue.
{ family, scope, focus ? [], laneKeys ? [], focusedRetarget ? false }:
let
  p = import ./execution-plan.nix { inherit family scope focus laneKeys; };
  rows = p.matrix.include;
  matrix = include: { inherit include; };
  groupKey = r: (import ./patched-llvm.nix { tool = r.tool; }).key + "--" + r.target + "--" + toString r.replica;
  eligible = builtins.filter (r: r.tool.kind == "patched-lld") rows;
  groups = if family != "linker" then [] else builtins.attrValues (builtins.mapAttrs (key: cases: {
    inherit key cases;
    inherit (builtins.head cases) tool target replica;
  }) (builtins.groupBy groupKey eligible));
  assemblyFamilies = if focusedRetarget then [ "retarget" ] else [ "retarget" "research" "minimal" ];
  cleanAssembly = map (f: { family = f; scope = "classic-clean"; laneKeys = if focusedRetarget then (import ./classic-retarget-recovery.nix).keys else []; }) assemblyFamilies;
  isAssembly = builtins.elem family [ "research" "retarget" "minimal" ];
in
assert !focusedRetarget || (family == "clean-link" && scope == "classic");
{
  schemaVersion = 1;
  inherit family scope;
  qualification = false;
  hostPreparation = p.packageMatrix or (matrix (if family == "clean-link" && scope != "classic" then [{ key = "llvm23-layout"; tool = { kind = "patched-lld"; version = "23"; }; }] else []));
  sdkPreparation = matrix (if family == "clean-link" then cleanAssembly else if isAssembly then rows else []);
  compilation = matrix (if isAssembly then rows else []);
  linking = matrix (if isAssembly then [] else rows);
  comparison = p.compare or (matrix []);
  groupedLinking = matrix groups;
  ungroupedLinking = matrix (if family == "linker" then builtins.filter (r: r.tool.kind != "patched-lld") rows else []);
  boundaries = if isAssembly then "existing adapter combines preparation and compilation" else if family == "linker" then "historical objects, diagnostic relinks only" else "fresh assembly prerequisites combine preparation and compilation";
}
