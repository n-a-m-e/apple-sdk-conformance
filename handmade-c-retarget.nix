# macOS-origin SDK controls; not original independent iOS SDK qualification.
let
  candidates = (import ./sdks.nix).candidates;
  ids = [ "tinygo-macos" "osxcross-open" "xenolith-open" "puredarwin" "scalino" "ravynos" "minidarwin" ];
  profile = (import ./minimal-build-profiles.nix).handmade;
  targets = [ profile.targets.device profile.targets.simulator ];
in {
  matrix.include = builtins.concatLists (map (sdk:
    builtins.concatLists (map (target:
      map (replica: { inherit sdk target replica; inherit (candidates.${sdk}) source; }) [ 1 2 ]
    ) (if sdk == "ravynos" then [ profile.targets.simulator ] else targets))
  ) ids);
}
