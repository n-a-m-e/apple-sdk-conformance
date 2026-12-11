# Read-only native command; never build or claim qualification.
{ pkgs }:
pkgs.writeShellApplication {
  name = "conformance-plan";
  runtimeInputs = [ pkgs.nix ];
  text = ''
    if [ "$#" != 1 ]; then echo 'usage: nix run .#plan -- PRESET' >&2; exit 2; fi
    export CONFORMANCE_PRESET="$1"
    nix eval --impure --json --expr 'let root = "${../.}"; p = builtins.getAttr (builtins.getEnv "CONFORMANCE_PRESET") (import (root + "/ci/experiment-presets.nix")); in import (root + "/ci/stage-plan.nix") { inherit (p) family scope; }'
  '';
}
