# Actual package roots used by the existing linker execution routes.
# Report-only; downloaded SDK artifacts and Apple tools are not Nix dependencies.
let
  inventory = import ./derivation-inventory.nix;
  versions = import ./llvm-versions.nix {};
  layouts = builtins.filter (v: builtins.hasAttr ("llvm" + v + "-layout") inventory.host) versions;
in
(map (v: { root = "host.llvm" + v + "-layout"; family = "linker"; scope = "llvm" + v + "-layout"; }) layouts) ++ [
  { root = "host.classic"; family = "clean-link"; scope = "classic"; }
  { root = "host.current"; family = "current-cctools"; scope = "diagnostic"; }
  { root = "host.llvm23-layout"; family = "clean-link"; scope = "modern"; }
]
