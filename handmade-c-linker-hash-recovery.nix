# Previously successful linker-only controls. No new SDKs or shared flags.
let
  p = (import ./minimal-build-profiles.nix).handmade;
  lanes = [
    { sdk = "pli-darwin"; target = p.targets.device; }
    { sdk = "pli-darwin"; target = p.targets.simulator; }
    { sdk = "zero-csharp-darwin"; target = p.targets.device; }
  ];
in {
  include = builtins.concatLists (map (lane: map (replica: lane // {
    inherit replica; run = 48531381272;
  }) [ 1 2 ]) lanes);
}
