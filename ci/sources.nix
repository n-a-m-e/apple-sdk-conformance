# Core build inputs are declared once, in flake.nix. The manifest holds
# Git tree provenance, on-demand fixture pins, and fixed-output archive hashes.
let
  manifest = builtins.fromJSON (builtins.readFile ./source-lock.json);
  flakeInputs = (import ../flake.nix).inputs;
  corePins = builtins.mapAttrs (name: input:
    let parts = builtins.match "github:([^/]+/[^/]+)/([0-9a-f]{40})" input.url;
    in assert parts != null;
    assert builtins.attrNames manifest.git.${name} == [ "tree" ];
    manifest.git.${name} // { repo = builtins.elemAt parts 0; rev = builtins.elemAt parts 1; }
  ) flakeInputs;
  lock = manifest // { git = manifest.git // corePins; };
  uri = name: if builtins.hasAttr name flakeInputs then flakeInputs.${name}.url
    else let p = lock.git.${name}; in "github:${p.repo}/${p.rev}";
in {
  inherit lock uri flakeInputs;
  llvmNixpkgs = version: uri (lock.llvm.${version}.nixpkgs or "nixpkgs");
  nixpkgs = uri "nixpkgs";
  handmade = uri "handmade";
  mold = uri "mold";
  llvmReleases = builtins.mapAttrs (_: v: v.version) lock.llvm;
  sdkReleases = lock.sdk;
  lit = uri "lit";
  cctools = { classic = uri "cctools"; tapi = uri "tapi"; dispatch = uri "dispatch"; };
}
