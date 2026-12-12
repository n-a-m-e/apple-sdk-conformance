# Shared immutable input manifest, with Git tree identities and archive hashes.
let
  lock = builtins.fromJSON (builtins.readFile ./source-lock.json);
  uri = name: let p = lock.git.${name}; in "github:${p.repo}/${p.rev}";
in {
  inherit lock uri;
  llvmNixpkgs = version: uri (lock.llvm.${version}.nixpkgs or "nixpkgs");
  nixpkgs = uri "nixpkgs";
  handmade = uri "handmade";
  mold = uri "mold";
  llvmReleases = builtins.mapAttrs (_: v: v.version) lock.llvm;
  sdkReleases = lock.sdk;
  lit = uri "lit";
  cctools = { classic = uri "cctools"; tapi = uri "tapi"; dispatch = uri "dispatch"; };
}
