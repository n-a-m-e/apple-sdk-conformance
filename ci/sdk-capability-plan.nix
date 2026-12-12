let
  registry = import ./registry.nix { experiment = null; };
  targets = (import ../minimal-build-profiles.nix).handmade.targets;
  rows = builtins.concatMap (sdk: map (target: {
    inherit sdk target; triple = targets.${target};
    runner = if registry.sdks.${sdk}.host == "macos" then "macos-26" else "ubuntu-24.04";
    stage = registry.sdks.${sdk}.stage;
  }) registry.sdks.${sdk}.targets) (builtins.attrNames registry.sdks);
in { include = builtins.concatMap (row: map (replica: row // { inherit replica; }) [ 1 2 ]) rows; }
