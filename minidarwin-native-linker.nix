# Reuse the pinned Nixpkgs LLD 21 build and its libLLVM. No Apple SDK.
let pkgs = (builtins.getFlake (import ./sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
in pkgs.llvmPackages_21.lld.overrideAttrs (old: {
  nativeBuildInputs = (old.nativeBuildInputs or []) ++ [ pkgs.python3 ];
  postPatch = (old.postPatch or "") + ''
    # Nixpkgs sets sourceRoot to the lld subdirectory before patchPhase.
    # Also tolerate a monorepo root if the package layout changes.
    if [ -d MachO ]; then
      ${pkgs.python3}/bin/python3 ${./scripts/minidarwin-lld21-experiment.py}
    elif [ -d lld/MachO ]; then
      (cd lld && ${pkgs.python3}/bin/python3 ${./scripts/minidarwin-lld21-experiment.py})
    else
      echo "Cannot locate LLD source root" >&2
      exit 1
    fi
  '';
})
