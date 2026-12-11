# Upstream matrix generator pilot only: no changes to SDK scheduling.
let
  upstream = builtins.getFlake "github:nix-community/nix-github-actions/f4158fa080ef4503c8f4c820967d946c2af31ec9";
  pkgs = (builtins.getFlake (import ../sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
  checks.x86_64-linux = import ./flake-checks.nix { inherit pkgs; };
in (upstream.lib.mkGithubMatrix { inherit checks; attrPrefix = "checks"; }).matrix
