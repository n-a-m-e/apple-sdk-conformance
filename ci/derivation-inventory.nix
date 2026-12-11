# Inventory only: host tools and original SDK derivations, never build outputs.
let
  cctools = import ./cctools-packages.nix;
  release = import ./release-sdk-sources.nix;
  candidates = (import ../sdks.nix).candidates;
  scalino = arch: (import ./scalino-sdk.nix { source = candidates.scalino.source; triple = arch + "-apple-darwin"; }).sysroot;
  mini = arch: import ./prepared-sdk.nix { sdk = "minidarwin"; inherit arch; };
in {
  host = cctools // {
    llvm18-layout = (import ./patched-llvm.nix { tool = { kind = "patched-lld"; version = "18"; }; }).package;
    llvm22-layout = (import ./patched-llvm.nix { tool = { kind = "patched-lld"; version = "22"; }; }).package;
    llvm23-layout = (import ./patched-llvm.nix { tool = { kind = "patched-lld"; version = "23"; }; }).package;
  };
  sdk = builtins.mapAttrs (sdk: _: (import ./prepared-sdk.nix { inherit sdk; }).original) release // {
    minidarwin-arm64 = (mini "arm64").original;
    minidarwin-arm64-retargeted = (mini "arm64").retargeted;
    minidarwin-x86_64 = (mini "x86_64").original;
    minidarwin-x86_64-retargeted = (mini "x86_64").retargeted;
    scalino-aarch64 = scalino "aarch64";
    scalino-x86_64 = scalino "x86_64";
    # Upstream package adapters: evaluation failures remain explicit.
    puredarwin = (builtins.getFlake candidates.puredarwin.source).legacyPackages.x86_64-linux.toolchain.apple-sdk;
    darling-nix = let upstream = builtins.getFlake candidates.darling-nix.source; pkgs = upstream.inputs.nixpkgs.legacyPackages.x86_64-linux; in (pkgs.callPackage (upstream.outPath + "/packages/darling") {}).sdk;
  };
}
