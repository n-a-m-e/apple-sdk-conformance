# Original historical relinks, grouped by route. Distinct input provenance
# and comparison semantics are retained (candidate objects vs shared controls).
{ scope ? "pilot" }:
let
  p = (import ../minimal-build-profiles.nix).handmade;
  pins = {
    "48534062567" = "d90f4412e88d7e3e7c934525adf330a723999a60";
    "48523197618" = "01bc936e6c3085048e6aef120102140acbf65c1b";
    "48523990058" = "61cda3a2483c446e7577918c2f366cc09e8792a6";
    "48543146690" = "d45d6a3732f1258a5d6cb9a51d440a53d34a9051";
    "48531381272" = "271b4ef68392248e6bf256843350a22896c4536f";
    "48506483952" = "507991ead65c4ab15341b56c9c96848e82142ce3";
    "48506578591" = "d506073c02c0cf4f794cbd9dd0595bde2be5f7d0";
    "48525512643" = "cdb2df8e5411e137d76628aa6db3dcb9ceadcdaf";
  };
  download = run: name: dest: { inherit run name dest; commit = pins.${run}; };
  lane = sdk: target: run: artifact: { inherit sdk target run artifact; };
  aligned = [
    (lane "bitten-darwin" p.targets.simulator "48534062567" "research-bitten-darwin--${p.targets.simulator}")
    (lane "graphics-gd" p.targets.device "48523197618" "linux-minimal-graphics-gd--${p.targets.device}")
    (lane "osxcross-open" p.targets.simulator "48523990058" "retarget-osxcross-open--${p.targets.simulator}")
    (lane "zig-darwin" p.targets.simulator "48543146690" "research-zig-darwin-full--${p.targets.simulator}")
  ];
  alignedSelected = builtins.filter (r: scope == "all" || scope == "aligned" || (builtins.elem scope ["pilot" "zig"] && r.sdk == "zig-darwin") || (scope == "osxcross" && r.sdk == "osxcross-open")) aligned;
  recovery = if builtins.elem scope ["pilot" "all" "recovery"] then (import ../handmade-c-linker-hash-recovery.nix).include else [];
  apple = target: replica: if target == p.targets.simulator then download "48506578591" ("minimal-apple-sdk-open-mac-" + toString replica) "apple" else download "48525512643" ("apple-reference-" + target + "-" + toString replica) "apple";
  alignedRows = builtins.concatLists (map (r: map (replica: {
    inherit (r) sdk target; inherit replica; route = "aligned";
    artifact = "relink-" + r.sdk + "-" + toString replica;
    inputs = [ (download r.run (r.artifact + "-" + toString replica) "candidate") (apple r.target replica) ];
  }) [1 2]) alignedSelected);
  recoveryRows = map (r: {
    inherit (r) sdk target replica; route = "recovery";
    artifact = "linker-recovery-" + r.sdk + "--" + r.target + "-" + toString r.replica;
    inputs = [
      (download (toString r.run) ("research-" + r.sdk + "--" + r.target + "-" + toString r.replica) "candidate")
      (download "48506483952" ("generated-c-" + r.target + "-" + toString r.replica) "reference")
      (apple r.target r.replica)
    ];
  }) recovery;
  alignedBaselines = [
    { run = "48535768005"; commit = "9193615277ad8d2fece2e3fec79e08e290e05270"; sdks = ["bitten-darwin" "graphics-gd"]; }
    { run = "48536060923"; commit = "a9994f58faba5bd5eb764b9e60762d4b95c23c43"; sdks = ["osxcross-open"]; }
    { run = "48543584998"; commit = "cc0101d75ea2373ad4c851f8830ea665540ab86a"; sdks = ["zig-darwin"]; }
  ];
  selectedBaselines = builtins.filter (b: builtins.any (r: builtins.elem r.sdk b.sdks) alignedSelected) alignedBaselines;
  comparisons = (if alignedRows != [] then [{ route = "aligned"; artifact = "aligned-relink-comparison"; baseline = ""; baselineCommit = ""; baselines = selectedBaselines; pattern = "relink-*"; dest = "results"; }] else [])
    ++ (if recoveryRows != [] then [{ route = "recovery"; artifact = "linker-hash-recovery-report"; baseline = "48545419975"; baselineCommit = "fb83999369d569286c6edbc46601eaab48c51db2"; pattern = "linker-recovery-*"; dest = "evidence"; }] else []);
in
assert builtins.elem scope ["pilot" "all" "aligned" "recovery" "zig" "osxcross"];
{ matrix.include = alignedRows ++ recoveryRows; compare.include = comparisons; qualification = false; }
