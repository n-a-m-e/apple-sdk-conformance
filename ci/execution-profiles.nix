# Execution policy, not qualification evidence. Existing family planners remain authoritative.
{ profile ? "report", family ? "research", scope ? "", changedPaths ? [], preset ? "" }:
let
  families = {
    research = { smoke = "zig-history"; full = "all"; dependencies = [ "handmade-c-research.nix" "scripts/research/" "scripts/handmade-research" ".github/workflows/handmade-c-research.yml" ]; };
    retarget = { smoke = "scalino-arm"; full = "all"; dependencies = [ "handmade-c-retarget.nix" "scripts/handmade-retarget-execute.sh" "scripts/prepare-retarget-adapter.sh" "ci/scalino-sdk.nix" "ci/prepared-sdk.nix" "scripts/resolve-prepared-sdk.sh" "scripts/resolve-release-sdk.sh" "scripts/resolve-minidarwin-sdk.sh" "scripts/handmade-retarget" ".github/workflows/handmade-c-retarget.yml" ]; };
    minimal = { smoke = "isim"; full = "all"; dependencies = [ "minimal-linux-matrix.nix" "scripts/minimal-linux-execute.sh" "scripts/prepare-minimal-adapter.sh" "ci/prepared-sdk.nix" "scripts/resolve-prepared-sdk.sh" "scripts/resolve-release-sdk.sh" "scripts/run-fresh-minimal-lit.sh" "tests/fresh-minimal/" ".github/workflows/minimal-linux-sdks.yml" ]; };
    linker = { smoke = "tinygo"; full = "all"; dependencies = [ "handmade-c-alternative-linkers.nix" "scripts/handmade-alternative" "ci/alternative-plan.nix" "ci/patched-llvm.nix" "minidarwin-native-linker.nix" ".github/workflows/handmade-c-alternative-linkers.yml" ]; };
    clean-link = { smoke = null; full = "both"; dependencies = [ ".github/workflows/reusable-clean-link.yml" "ci/clean-link-plan.nix" ]; };
  };
  ids = builtins.attrNames families;
  prefix = p: s: builtins.substring 0 (builtins.stringLength p) s == p;
  owners = path: builtins.filter (id: builtins.any (p: prefix p path) families.${id}.dependencies) ids;
  # Unknown executable/config changes conservatively affect every family.
  impacted = path: if prefix "docs/" path || path == "README.md" then []
    else let direct = owners path; in
      if direct == [] then ids else builtins.attrNames (builtins.listToAttrs (map (id: { name = id; value = true; })
        (direct ++ (if builtins.any (id: builtins.elem id [ "research" "retarget" "minimal" ]) direct then [ "clean-link" ] else []))));
  affected = if changedPaths == [] then ids else builtins.filter (id: builtins.any (path: builtins.elem id (impacted path)) changedPaths) ids;
  presetRow = if preset == "" then null else (import ./experiment-presets.nix).${preset};
  effectiveFamily = if presetRow == null then family else presetRow.family;
  selectedScope = if presetRow != null then presetRow.scope else if profile == "smoke" then families.${family}.smoke
    else if profile == "full" then families.${family}.full else scope;
  plan = id: s: if builtins.elem id [ "research" "retarget" ] then import ./assembly-plan.nix { family = id; scope = s; allowSharding = true; }
    else import ./execution-plan.nix { family = id; scope = s; };
  inventory = map (id: let p = plan id families.${id}.full; in {
    family = id; inherit (families.${id}) smoke full;
    jobs = builtins.length p.matrix.include;
    specialScopes = if id == "minimal" then [ "isim-device" ] else [];
  }) ids;
  # Only bounded, explicitly audited smoke paths execute on main pushes.
  # Existing registry push triggers remain responsible for their own cohorts.
  automaticPaths = [ "scripts/verify-sdk-preparation.sh" "scripts/fetch-pinned-source.sh" "ci/sdk-adapters.nix" "scripts/run-sdk-tests.sh" "tests/fresh-sdk/" "scripts/check-unsigned-macho.sh" "tests/evidence/unsigned-macho.check" "scripts/record-compiled-object.sh" "scripts/package-canonical-app.sh" "scripts/assemble-padmint-sdk.py" ".github/actions/resolve-handmade-profile/" ".github/actions/fetch-pinned-sdk-source/" ".github/actions/publish-sdk-evidence/" ".github/actions/plan-sdk-assembly/" "ci/execution-plan.nix" "ci/assembly-plan.nix" ];
  # Exact previous direct push contracts. Retain the same scope, including
  # the experimental device-only route; never select an entire SDK suite.
  registryTriggers = [
    { family = "research"; scope = "zig-history"; paths = [ "handmade-c-research.nix" ]; }
    { family = "retarget"; scope = "scalino-arm"; paths = [ "minimal-build-profiles.nix" "sdks.nix" "handmade-c-retarget.nix" ]; }
    { family = "minimal"; scope = "isim-device"; paths = [ "minimal-build-profiles.nix" "minimal-linux-matrix.nix" ]; }
  ];
  # Explicit bounded research recovery request; ordinary shared changes retain smoke policy.
  # Never silently lift the deterministic device retry hold for generic changes.
  recoveryRequest = builtins.elem "ci/fresh-recovery-pilot.nix" changedPaths;
  recoveryTriggers = if recoveryRequest then import ./fresh-recovery-pilot.nix else [];
  direct = if recoveryRequest then recoveryTriggers else builtins.filter (r: builtins.any (path: builtins.elem path changedPaths) r.paths) registryTriggers;
  autoFamilies = if changedPaths != [] && direct == [] && builtins.any (path: builtins.any (p: prefix p path) automaticPaths) changedPaths then [ "research" "retarget" "minimal" ]
    else if changedPaths != [] && direct == [] then builtins.filter (id: builtins.any (p: builtins.any (path: prefix p path) changedPaths) families.${id}.dependencies) [ "research" "retarget" "minimal" ]
    else [];
  automatic = if direct != [] then map (r: { inherit (r) family scope; jobs = builtins.length (plan r.family r.scope).matrix.include; }) direct
    else map (id: { family = id; scope = families.${id}.smoke; jobs = builtins.length (plan id families.${id}.smoke).matrix.include; }) autoFamilies;
  selected = if profile == "report" then null else {
    family = effectiveFamily; scope = selectedScope;
    jobs = builtins.length (plan effectiveFamily selectedScope).matrix.include;
  };
  graph = [
    { from = "registry"; to = "plan"; }
    { from = "plan"; to = "sdk-assembly"; }
    { from = "plan"; to = "host-toolchain"; }
    { from = "plan"; to = "native-reference"; }
    { from = "sdk-assembly"; to = "link-replicas"; }
    { from = "host-toolchain"; to = "link-replicas"; }
    { from = "native-reference"; to = "comparison"; }
    { from = "link-replicas"; to = "comparison"; }
    { from = "comparison"; to = "dashboard"; }
    { from = "dashboard"; to = "focused-retry-plan"; }
  ];
in
assert builtins.elem profile [ "report" "smoke" "focused" "full" ];
assert builtins.hasAttr family families;
assert builtins.foldl' (n: r: n + r.jobs) 0 automatic <= 16;
assert preset == "" || profile == "focused";
assert profile != "focused" || scope != "" || preset != "";
assert profile != "smoke" || selectedScope != null;
{ inherit profile affected inventory selected graph automatic; qualification = false; }
