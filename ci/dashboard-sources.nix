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
  ];
  inherit (classic) nativeRun openRun;
}
