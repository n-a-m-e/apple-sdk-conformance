# Add only independently validated, bounded SDK and linker scopes. Never suppress path-based smoke.
{ existing, recommendation, maxJobs ? 16 }:
let
  holds = import ./retry-holds.nix;
  count = rows: builtins.foldl' (n: r: n + r.jobs) 0 rows;
  candidates = if recommendation.complete then recommendation.recommended else [];
  add = state: r:
    let
      assembly = builtins.elem r.family [ "research" "retarget" "minimal" ];
      linker = r.family == "linker" && (r.scope == "tinygo" || builtins.match "llvm(17|18|19|20|21|22|23)-layout" r.scope != null);
      supported = (assembly || linker) && !(r.reviewOnly or false);
      raw = if assembly then import ./assembly-plan.nix { inherit (r) family scope; allowSharding = true; }
        else import ./alternative-plan.nix { inherit (r) scope; };
      plan = raw // { count = builtins.length raw.matrix.include; };
      p = if supported then builtins.tryEval (builtins.deepSeq plan plan) else { success = false; value = null; };
      active = assembly && p.success && builtins.any (row: builtins.any (h: h.active && h.family == r.family && h.lane == row.sdk + "--" + row.target) holds) p.value.matrix.include;
      same = builtins.any (x: x.family == r.family && x.scope == r.scope) state.selected;
      overlap = builtins.any (x: x.family == r.family) state.selected;
      fits = p.success && count state.selected + p.value.count <= maxJobs;
      reason = if !supported then "review-or-non-assembly" else if !p.success then "invalid-scope" else if active then "active-hold" else if overlap then "existing-family-selection" else if !fits then "job-budget" else null;
    in if same then state
       else if reason != null then state // { deferred = state.deferred ++ [ (r // { inherit reason; }) ]; }
       else state // { selected = state.selected ++ [{ inherit (r) family scope; jobs = p.value.count; }]; added = state.added ++ [ r ]; };
  result = builtins.foldl' add { selected = existing; added = []; deferred = []; } candidates;
in
assert count existing <= maxJobs;
assert count result.selected <= maxJobs;
result // { complete = recommendation.complete; retainedExisting = true; qualification = false; }
