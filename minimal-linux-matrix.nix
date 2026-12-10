# Every registered candidate is represented; executable experiments are separated
# from non-iOS runtimes, policy blocks and missing standalone SDKs.
let
  refs = import ./minimal-references.nix;
  candidates = (import ./sdks.nix).candidates;
  targets = (import ./minimal-build-profiles.nix).handmade.targets;
  sim = targets.simulator;
  dev = targets.device;
  legacy = "armv7-apple-ios3.0";
  routes = {
    isim = { targets = [ sim ]; adapter = "isim"; scope = "application"; };
    graphics-gd = { targets = [ dev ]; adapter = "graphics"; scope = "exploratory-provenance"; };
    apple-sdk-gen = { targets = [ sim dev ]; adapter = "generated"; scope = "exploratory-live-inputs"; };
    zig-darwin = { targets = [ sim dev ]; adapter = "zig"; scope = "experimental-ios-libc"; };
    padmint = { targets = [ dev ]; adapter = "padmint"; scope = "experimental-module-sdk"; };
    touchhle = { targets = [ legacy ]; adapter = "touchhle"; scope = "legacy"; };
    omarchy = { targets = [ dev ]; adapter = "omarchy-headers"; scope = "compile-only"; };
    gamepack-mini = { targets = [ sim dev ]; adapter = "gamepack-headers"; scope = "compile-only"; };
    kuna-minimal-objc = { targets = [ dev ]; adapter = "kuna-headers"; scope = "compile-only"; };
  };
  catalog = builtins.mapAttrs (sdk: candidate:
    { inherit (candidate) source target; declaredScope = candidate.application.scope;
      reason = candidate.blocker or ""; }
    // (routes.${sdk} or { targets = []; adapter = null; scope = candidate.application.scope; })
  ) candidates;
  lanes = builtins.concatLists (map (sdk:
    map (target: { inherit sdk target; inherit (catalog.${sdk}) adapter scope;
      id = sdk + "--" + target; }) catalog.${sdk}.targets
  ) (builtins.attrNames catalog)) ++ [
    { sdk = "isim"; target = dev; adapter = "isim"; scope = "experimental-device-c-only"; id = "isim--" + dev; }
  ];
in {
  inherit catalog lanes;
  inherit (refs) refs order;
  matrix.include = builtins.concatLists (map (lane:
    map (replica: lane // { inherit replica; }) [ 1 2 ]
  ) lanes);
}
