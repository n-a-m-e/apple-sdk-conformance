# Core build inputs are declared once in flake.nix and resolved by flake.lock.
# On-demand Git revisions and fixed-output release hashes are data, not a second lock.
let
  manifest = builtins.fromJSON (builtins.readFile ./source-lock.json);
  flakeInputs = (import ../flake.nix).inputs;
  corePins = builtins.mapAttrs (name: input:
    let parts = builtins.match "github:([^/]+/[^/]+)/([0-9a-f]{40})([?]dir=(.*))?" input.url;
    in assert parts != null;
    { repo = builtins.elemAt parts 0; rev = builtins.elemAt parts 1; }
      // (if builtins.elemAt parts 3 == null then {} else { dir = builtins.elemAt parts 3; })
  ) flakeInputs;
  lock = manifest // { git = manifest.git // corePins; };
  uri = name: if builtins.hasAttr name flakeInputs then flakeInputs.${name}.url
    else let p = lock.git.${name}; in "github:${p.repo}/${p.rev}";
  # Preserve known NAR identities for optional sources.
  fetch = name: let p = lock.git.${name}; parts = builtins.split "/" p.repo;
    in builtins.fetchTree (if p ? narHash then {
      type = "github"; owner = builtins.elemAt parts 0; repo = builtins.elemAt parts 2;
      inherit (p) rev narHash;
    } else uri name);
in {
  inherit lock uri fetch flakeInputs;
  llvmNixpkgs = version: uri (lock.llvm.${version}.nixpkgs or "nixpkgs");
  nixpkgs = uri "nixpkgs";
  handmade = uri "handmade";
  mold = uri "mold";
  llvmReleases = builtins.mapAttrs (_: v: v.version) lock.llvm;
  sdkReleases = lock.sdk;
  lit = uri "lit";
  cctools = { classic = uri "cctools"; tapi = uri "tapi"; dispatch = uri "dispatch"; };
}
