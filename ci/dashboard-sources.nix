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
    { id = "fresh-classic-full-parity"; run = "48675708761"; artifact = "clean-classic-comparison"; schema = "fresh-comparison"; }
    { id = "research-components"; run = "48614899619"; artifact = "research-component-comparison"; schema = "component-comparison"; }
    { id = "retarget-assembly"; run = "48620597326"; artifact = "retarget-comparison"; schema = "retarget-comparison"; }
    { id = "minimal-assembly"; run = "48617186784"; artifact = "minimal-linux-comparison"; schema = "minimal-comparison"; }
    { id = "minimal-cross-host"; run = "48500425371"; artifact = "minimal-comparison"; schema = "cross-host-comparison"; }
    { id = "classic-standard-arm"; run = "48599494122"; artifact = "classic-all-comparison-arm64-apple-ios17.0"; schema = "classic-standard"; }
    { id = "classic-standard-x86"; run = "48599494122"; artifact = "classic-all-comparison-x86_64-apple-ios17.0-simulator"; schema = "classic-standard"; }
    { id = "classic-tinygo-arm"; run = "48600811865"; artifact = "tinygo-classic-comparison-arm64-apple-ios17.0"; schema = "classic-tinygo"; }
    { id = "classic-tinygo-x86"; run = "48600811865"; artifact = "tinygo-classic-comparison-x86_64-apple-ios17.0-simulator"; schema = "classic-tinygo"; }
    { id = "isim-device-retry"; run = "48648615508"; artifact = "minimal-linux-comparison"; schema = "minimal-comparison"; }
    { id = "shared-llvm23-pilot"; run = "48647878558"; artifact = "handmade-alternative-linkers-matrix"; schema = "relink-diagnostic"; }
    { id = "sharded-research-smoke"; run = "48648615508"; artifact = "sharded-research-comparison"; schema = "component-comparison"; }
    { id = "sharded-retarget-smoke"; run = "48648615508"; artifact = "sharded-retarget-comparison"; schema = "retarget-comparison"; }
    { id = "minidarwin-nix-adoption"; run = "48652230824"; artifact = "retarget-comparison"; schema = "retarget-comparison"; }
    { id = "release-sdk-tree-parity"; run = "48653376059"; artifact = "release-sdk-parity-report"; schema = "sdk-preparation-parity"; }
    { id = "release-sdk-adoption-minimal"; run = "48653851814"; artifact = "minimal-linux-comparison"; schema = "minimal-comparison"; }
    { id = "release-sdk-adoption-ravynos"; run = "48653851814"; artifact = "retarget-comparison"; schema = "retarget-comparison"; }
    { id = "llvm-cross-run-replay"; run = "48653651934"; artifact = "handmade-alternative-linkers-matrix"; schema = "relink-diagnostic"; }
    { id = "mold-uuid-qualified"; run = "48786260042"; artifact = "non-llvm-minimal-report"; schema = "mold-uuid-controls"; }
    { id = "mold-genuine-handmade"; run = "48787926167"; artifact = "handmade-mold-uuid-report"; schema = "mold-executable"; }
    { id = "mold-synthetic-handmade"; run = "48878118585"; artifact = "synthetic-identity-diagnostic-report"; schema = "mold-synthetic-executable"; }
    { id = "mold-shared-and-classic"; run = "48873900608"; artifact = "metadata-route-report"; schema = "metadata-route-executable"; }
  ];
  inherit (classic) nativeRun openRun;
}
