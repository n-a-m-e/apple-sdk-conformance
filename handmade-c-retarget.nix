# macOS-origin SDK controls; not original independent iOS SDK qualification.
let
  candidates = (import ./sdks.nix).candidates;
  ids = [ "tinygo-macos" "osxcross-open" "xenolith-open" "puredarwin" "scalino" ];
  targets = [ "arm64-apple-ios17.0" "x86_64-apple-ios17.0-simulator" ];
in {
  matrix.include = builtins.concatLists (map (sdk:
    builtins.concatLists (map (target:
      map (replica: { inherit sdk target replica; inherit (candidates.${sdk}) source; }) [ 1 2 ]
    ) targets)
  ) ids);
}
