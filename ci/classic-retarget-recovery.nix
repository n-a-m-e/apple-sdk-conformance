# The six retarget families affected by the aborted full classic link jobs.
let
  ids = [ "minidarwin" "osxcross-open" "puredarwin" "tinygo-macos" "xenolith-open" "scalino" ];
  rows = (import ../handmade-c-retarget.nix).matrix.include;
  keys = builtins.attrNames (builtins.listToAttrs (map (r: { name = r.sdk + "--" + r.target; value = true; }) (builtins.filter (r: builtins.elem r.sdk ids) rows)));
in assert builtins.length keys == 12; { inherit ids keys; }
