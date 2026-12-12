# Source-only and core build inputs use the native flake lock.
# Release hashes and the isolated upstream PureDarwin flake remain explicit data.
let
  manifest = builtins.fromJSON (builtins.readFile ./source-lock.json);
  flakeInputs = (import ../flake.nix).inputs;
  corePins = builtins.mapAttrs (name: input:
    let parts = builtins.match "github:([^/]+/[^/]+)/([0-9a-f]{40})([?]dir=(.*))?" input.url;
    in assert parts != null;
    (manifest.git.${name} or {}) // { repo = builtins.elemAt parts 0; rev = builtins.elemAt parts 1; }
      // (if builtins.elemAt parts 3 == null then {} else { dir = builtins.elemAt parts 3; })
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
