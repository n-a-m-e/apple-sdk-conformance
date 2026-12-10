# Inventory only: host tools and original SDK derivations, never build outputs.
let
  cctools = import ./cctools-packages.nix;
  release = import ./release-sdk-sources.nix;
  mini = arch: (import ./minidarwin-sdk.nix { inherit arch; }).original;
in {
  host = cctools // {
    llvm23-layout = (import ./patched-llvm.nix { tool = { kind = "patched-lld"; version = "23"; }; }).package;
  };
  sdk = builtins.mapAttrs (sdk: _: (import ./release-sdk.nix { inherit sdk; }).original) release // {
    minidarwin-arm64 = mini "arm64";
    minidarwin-x86_64 = mini "x86_64";
  };
}
