# Unmodified upstream release; fixed source hash published by QBE.
let
  registry = import ../sdks.nix;
  pkgs = (builtins.getFlake registry.nixpkgs).legacyPackages.${builtins.currentSystem};
in pkgs.qbe.overrideAttrs (_: {
  version = "1.3";
  src = pkgs.fetchurl {
    url = "https://c9x.me/compile/release/qbe-1.3.tar.xz";
    sha256 = "d587905d620dc5e1d2bfa7c2cc642b9b837aa89a3188c6e37b53d756cf66e320";
  };
})
