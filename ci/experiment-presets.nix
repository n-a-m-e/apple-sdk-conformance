# Composable execution selections. Existing planners remain the only source of matrix rows.
let
  focused = { profile = "focused"; replicas = 2; qualification = false; };
  linker = focused // { family = "linker"; };
  minimal = focused // { family = "minimal"; };
  retarget = focused // { family = "retarget"; };
in {
  llvm22 = linker // { scope = "llvm22-layout"; };
  modern-reservation = linker // { scope = "modern-reservation"; };
  llvm23 = linker // { scope = "llvm23-layout"; };
  retarget-hash-recovery = retarget // { scope = "hash-recovery"; };
  isim = minimal // { scope = "isim"; };
  research-link = focused // { family = "research"; scope = "stage-link"; };
  component-recovery = focused // { family = "research"; scope = "remaining-compile"; };
  component-header-retry = focused // { family = "research"; scope = "component-header-retry"; };
  component-header-final-pair = focused // { family = "research"; scope = "component-header-final-pair"; };
  dispatch-header-retry = focused // { family = "research"; scope = "dispatch-header-retry"; };
  classic = focused // { family = "clean-link"; scope = "classic"; };
}
