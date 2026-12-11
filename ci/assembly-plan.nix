# Common declarative SDK assembly scope planner; assembly adapters themselves
# remain in the upstream-specific workflows. Preserve each existing selection.
{ family, scope, laneKeys ? [], allowSharding ? false }:
let
  retarget = import ../handmade-c-retarget.nix;
  research = import ../handmade-c-research.nix;
  minimal = import ../minimal-linux-matrix.nix;
  profile = (import ../minimal-build-profiles.nix).handmade;
  dev = profile.targets.device;
  among = xs: r: builtins.elem r.sdk xs;
  stageNames = (import ./sdk-adapters.nix).research.stageOrder;
  stageScopes = builtins.listToAttrs (map (stage: { name = "stage-" + stage; value = stage; }) stageNames);
  stage = stageScopes.${scope} or null;
  declaredStages = import ./adapter-stages.nix;
  stageSelect = r: builtins.elem stage (declaredStages family r);
  retargetScopes = {
    all = _: true;
    classic-clean = _: true;
    sdk-recovery = r: r.sdk == "darling-nix" || (r.sdk == "scalino" && r.target == dev);
    scalino-arm = r: r.sdk == "scalino" && r.target == dev;
    ravynos-recovery = among [ "ravynos" ];
    unresolved = among [ "osxcross-open" "puredarwin" ];
    apple-pending = among [ "tinygo-macos" "xenolith-open" "scalino" ];
    new-releases = among [ "ravynos" "minidarwin" ];
    darling = among [ "darling-nix" ];
    hash-recovery = r: r.sdk == "minidarwin" || (r.sdk == "osxcross-open" && r.target == dev);
    apple-arm = r: (r.target == dev && r.sdk != "darling-nix") || builtins.elem r.sdk [ "osxcross-open" "minidarwin" ];
  };
  researchScopes = {
    all = _: true;
    classic-clean = among research.classicClean;
    zig-history = among research.zigHistory;
    remaining-compile = among research.remainingCompile;
    component-header-retry = among [ "malloc-resolved" "dispatch-resolved" "swift-dispatch-resolved" ];
    component-header-final-pair = among [ "malloc-resolved" "dispatch-resolved" ];
    dispatch-header-retry = among [ "dispatch-resolved" ];
    hash-recovery = among research.hashRecovery;
    zig-retry = among [ "zig-darwin-full" ];
    source-recovery = among research.sourceRecovery;
    compile-recovery = among research.compileRecovery;
    bitten = among [ "bitten-darwin" ];
    recent = among research.recent;
    new = among [ "vinix-ios" "refract-ios" "vphone-linux-sdk" "kakehashi" "finch" "asteros" "burdettie-os" "darwin-port" "noai-darling" "open-apple-macros" ];
  };
  minimalSelect = r:
    if r.scope == "experimental-device-c-only" then scope == "isim-device"
    else if scope == "isim-device" then false
    else if stage != null then stageSelect r
    else (scope == "classic-clean" && (builtins.elem r.adapter [ "isim" "graphics" "padmint" "generated" ] || r.scope == "compile-only"))
      || scope == "all" || (scope == "handmade-c" && r.adapter != "generated") || r.sdk == scope
      || (scope == "object-controls" && builtins.elem r.sdk [ "graphics-gd" "omarchy" ]);
  chosen = if family == "retarget" then
    { matrix.include = builtins.filter (if stage != null then stageSelect else retargetScopes.${scope} or (throw "unknown retarget scope")) retarget.matrix.include; }
  else if family == "research" then
    { matrix.include = builtins.filter (if stage != null then stageSelect else researchScopes.${scope} or (throw "unknown research scope")) research.matrix.include; }
  else if family == "minimal" then minimal // {
    lanes = builtins.filter minimalSelect minimal.lanes;
    matrix.include = builtins.filter minimalSelect minimal.matrix.include;
    order = if stage != null || builtins.elem scope [ "handmade-c" "classic-clean" "isim-device" ] then [ "handmade-c" ] else minimal.order;
  } else throw "unknown assembly family";
  key = r: r.sdk + "--" + r.target;
  selected = r: laneKeys == [] || builtins.elem (key r) laneKeys;
  filtered = chosen // { matrix.include = builtins.filter selected chosen.matrix.include; }
    // (if family == "minimal" then { lanes = builtins.filter selected chosen.lanes; } else {});
  rows = filtered.matrix.include;
  ids = map (r: r.sdk + "--" + r.target + "--" + toString r.replica) rows;
  unique = builtins.length ids == builtins.length (builtins.attrNames (builtins.listToAttrs (map (id: { name = id; value = true; }) ids)));
in
assert rows != [];
assert unique;
assert allowSharding || builtins.length rows <= 256;
assert builtins.all (k: builtins.any (r: key r == k) rows) laneKeys;
assert builtins.all (r: r.target == "none" || builtins.length (builtins.filter (x: x.sdk == r.sdk && x.target == r.target) rows) == 2) rows;
filtered // { inherit family scope laneKeys; count = builtins.length rows; }
