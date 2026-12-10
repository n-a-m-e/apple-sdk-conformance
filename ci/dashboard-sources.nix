# Historical reports are immutable evidence locations, never handwritten results.
let classic = import ./classic-recovery.nix;
in {
  sources = [
    { id = "classic-recovery"; run = "48635223472"; artifact = "classic-recovery-dashboard"; schema = "classic-dashboard"; }
    { id = "fresh-modern"; run = "48612428056"; artifact = "clean-modern-comparison"; schema = "fresh-comparison"; }
    { id = "zig-open-llvm"; run = "48622004958"; artifact = "zig-open-llvm-comparison"; schema = "open-llvm-comparison"; }
    { id = "modern-versions"; run = "48634157608"; artifact = "recovered-modern-versions"; schema = "relink-diagnostic"; }
    { id = "binder"; run = "48634157608"; artifact = "recovered-binder"; schema = "relink-diagnostic"; }
    { id = "padding"; run = "48634157608"; artifact = "recovered-padding"; schema = "relink-diagnostic"; }
    { id = "tinygo"; run = "48634157608"; artifact = "recovered-tinygo"; schema = "relink-diagnostic"; }
    { id = "sim-combined"; run = "48632086450"; artifact = "handmade-alternative-linkers-matrix"; schema = "relink-diagnostic"; }
    { id = "sim-alignment"; run = "48632808199"; artifact = "handmade-alternative-linkers-matrix"; schema = "relink-diagnostic"; }
    { id = "fresh-classic"; run = "48603779007"; artifact = "clean-classic-comparison"; schema = "fresh-comparison"; }
    { id = "research-components"; run = "48614899619"; artifact = "research-component-comparison"; schema = "component-comparison"; }
    { id = "retarget-assembly"; run = "48620597326"; artifact = "retarget-comparison"; schema = "retarget-comparison"; }
    { id = "minimal-assembly"; run = "48617186784"; artifact = "minimal-linux-comparison"; schema = "minimal-comparison"; }
    { id = "minimal-cross-host"; run = "48500425371"; artifact = "minimal-comparison"; schema = "cross-host-comparison"; }
  ];
  inherit (classic) nativeRun openRun;
}
