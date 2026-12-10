# Reuse the pinned Nixpkgs LLD 21 build and its libLLVM. No Apple SDK.
let pkgs = (builtins.getFlake (import ./sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
in pkgs.llvmPackages_21.lld.overrideAttrs (old: {
  nativeBuildInputs = (old.nativeBuildInputs or []) ++ [ pkgs.python3 ];
  postPatch = (old.postPatch or "") + ''
    cd lld
    ${pkgs.python3}/bin/python3 ${./scripts/minidarwin-lld21-experiment.py}
    cd ..
  '';
})
