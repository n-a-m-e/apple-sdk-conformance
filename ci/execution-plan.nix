# One execution-plan interface; preserve each family's exact existing matrix.
{ family, scope, laneKeys ? [], focus ? [], shard ? null, maxJobs ? 64, weights ? {} }:
let
  isAssembly = builtins.elem family [ "research" "retarget" "minimal" ];
  base = if isAssembly then import ./assembly-plan.nix {
    inherit family scope laneKeys;
    allowSharding = shard != null;
  } else if family == "linker" then import ./alternative-plan.nix { inherit scope focus; }
  else if family == "clean-link" then import ./clean-link-plan.nix { inherit scope; }
  else throw "Unknown execution family: " + family;
  shards = import ./shard-matrix.nix { rows = base.matrix.include; inherit maxJobs weights; };
in
assert shard == null || (isAssembly && family != "minimal");
assert laneKeys == [] || isAssembly;
assert focus == [] || family == "linker";
if shard == null then base else
  assert shard >= 0 && shard < builtins.length shards;
  (builtins.elemAt shards shard) // { inherit family scope laneKeys; }
