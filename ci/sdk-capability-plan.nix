# Select existing test routes by declared adapter stages, not inferred success.
{ requiredStages ? [], family ? "all" }:
let
  adapters = import ./sdk-adapters.nix;
  research = import ../handmade-c-research.nix;
  families = [ "research" "retarget" "minimal" ];
  prefix = f: if f == "minimal" then "linux-minimal" else f;
  lanes = builtins.concatLists (map (f:
    map (r:
      let
        source = if f == "research" then research.adapters.${r.sdk}.candidate or r.sdk else r.sdk;
        stages = if f == "research" then builtins.filter (s: builtins.elem r.mode adapters.research.stages.${s}.modes) adapters.research.stageOrder
          else if f == "retarget" then [ "assembledHeaders" "link" ]
          else if r.scope == "compile-only" then [ "originalHeaders" ]
          else [ "assembledHeaders" "link" ];
        selected = (family == "all" || family == f) && builtins.all (s: builtins.elem s stages) requiredStages;
      in { family = f; inherit (r) sdk target; candidate = source; route = prefix f + "-" + r.sdk; inherit stages selected;
        reason = if family != "all" && family != f then "family-filter" else if selected then "declared-adapter-stage" else "required-stage-not-declared";
      }) (builtins.filter (r: r.replica == 1) ((import ./assembly-plan.nix { family = f; scope = "all"; allowSharding = true; }).matrix.include)))
    families);
in
assert family == "all" || builtins.elem family families;
assert builtins.all (s: builtins.elem s adapters.research.stageOrder) requiredStages;
{ schemaVersion = 1; inherit requiredStages lanes; qualification = false; meaning = "Existing adapter execution intent only, never measured SDK capability"; }
