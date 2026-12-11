# Composable execution selections. Existing planners remain the only source of matrix rows.
let
  focused = { profile = "focused"; replicas = 2; qualification = false; };
  linker = focused // { family = "linker"; };
  minimal = focused // { family = "minimal"; };
  retarget = focused // { family = "retarget"; };
in {
  llvm22 = linker // { scope = "llvm22-layout"; };
  llvm23 = linker // { scope = "llvm23-layout"; };
  retarget-hash-recovery = retarget // { scope = "hash-recovery"; };
  isim = minimal // { scope = "isim"; };
  research-link = focused // { family = "research"; scope = "stage-link"; };
  classic = focused // { family = "clean-link"; scope = "classic"; };
}
