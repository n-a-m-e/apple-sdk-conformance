# Immutable historical artifact-only cohorts; no candidate rebuilding.
{ scope ? "recovery" }:
let
  plan = s: (import ./alternative-plan.nix { scope = s; }).compare.include;
  tools = s: builtins.concatStringsSep " " (map (r: r.tool.id) (plan s));
  rows = [
    { cohort = "modern-versions"; run = "48615443603"; commit = "93be5bc7a553e0952c5cdd6a4e2d5765e471348a"; pattern = "alternative-llvm*-modern-layout--*"; tools = tools "modern-multi"; }
    { cohort = "binder"; run = "48618441762"; commit = "2ae511ef275137f574caf63dc64b3f8bcde9e6c1"; pattern = "alternative-llvm*-modern-no-opportunistic-binder--*"; tools = tools "binder"; }
    { cohort = "padding"; run = "48621143708"; commit = "707ee63019c72142f1e393b681ddc1faa3661a0e"; pattern = "alternative-llvm*-sim-headerpad-*--*"; tools = tools "simulator-padding"; }
    { cohort = "tinygo"; run = "48617828026"; commit = "88f12bdcf739759ef75e56c28e20e30800b40df3"; pattern = "alternative-llvm23-modern-layout--*"; tools = tools "tinygo"; }
  ];
  recovery = map (r: r // { artifact = "recovered-" + r.cohort; baseline = "48634157608"; baselineCommit = "5c134946d7ac43690acf8a3ebf99eb11f673c9f8"; parity = true; }) rows;
  snapshot = (builtins.head rows) // { cohort = "snapshot"; artifact = "interim-modern-linker-comparison"; baseline = "48634157608"; baselineCommit = "5c134946d7ac43690acf8a3ebf99eb11f673c9f8"; parity = true; };
  selected = if scope == "snapshot" then [ snapshot ] else if scope == "all" then recovery ++ [ snapshot ] else recovery;
in
assert builtins.elem scope [ "recovery" "snapshot" "all" ];
assert map (r: builtins.length (builtins.filter builtins.isString (builtins.split " " r.tools))) rows == [ 7 2 10 1 ];
{ matrix.include = selected; qualification = false; }
