# Core build inputs are declared once in flake.nix and resolved by flake.lock.
# On-demand Git revisions and fixed-output release hashes are data, not a second lock.
let
  manifest = builtins.fromJSON (builtins.readFile ./source-lock.json);
  official = builtins.fromJSON (builtins.readFile ./official-sources.json);
  flakeInputs = (import ../flake.nix).inputs;
  corePins = builtins.mapAttrs (name: input:
    let parts = builtins.match "github:([^/]+/[^/]+)/([0-9a-f]{40})([?]dir=(.*))?" input.url;
    in assert parts != null;
    { repo = builtins.elemAt parts 0; rev = builtins.elemAt parts 1; }
      // (if builtins.elemAt parts 3 == null then {} else { dir = builtins.elemAt parts 3; })
  ) flakeInputs;
  lock = manifest // { git = manifest.git // corePins; };
  uri = name: if builtins.hasAttr name flakeInputs then flakeInputs.${name}.url
    else if builtins.hasAttr name official then let p = official.${name}; in "github:${p.owner}/${p.repo}/${p.rev}"
    else let p = lock.git.${name}; in "github:${p.repo}/${p.rev}";
  # Preserve the already verified NAR identity for optional application sources.
  fetch = name: builtins.fetchTree (if builtins.hasAttr name official
    then builtins.removeAttrs official.${name} [ "lastModified" ] else uri name);
in {
  inherit lock uri fetch official flakeInputs;
  llvmNixpkgs = version: uri (lock.llvm.${version}.nixpkgs or "nixpkgs");
  nixpkgs = uri "nixpkgs";
  handmade = uri "handmade";
  mold = uri "mold";
  llvmReleases = builtins.mapAttrs (_: v: v.version) lock.llvm;
  sdkReleases = lock.sdk;
  lit = uri "lit";
  cctools = { classic = uri "cctools"; tapi = uri "tapi"; dispatch = uri "dispatch"; };
}
