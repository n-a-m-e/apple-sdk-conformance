# Native flake references supply immutable source and build-input identities.
let
  manifest = builtins.fromJSON (builtins.readFile ./source-lock.json);
  flakeInputs = (import ../flake.nix).inputs;
  corePins = builtins.mapAttrs (name: input:
    builtins.parseFlakeRef input.url // (manifest.git.${name} or {})
  ) flakeInputs;
  lock = manifest // { git = corePins; };
  uri = name: flakeInputs.${name}.url;
in {
  inherit lock uri flakeInputs;
  llvmNixpkgs = version: lock.llvm.${version}.nixpkgs or "nixpkgs";
  llvmReleases = builtins.mapAttrs (_: v: v.version) lock.llvm;
  sdkReleases = lock.sdk;
}
