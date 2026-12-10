# Derive versions once from the shared toolchain registry.
{ scope ? "all", reuseQualified ? false }:
let
  versions = map (t: t.version) (builtins.filter (t: t.kind == "lld") (import ../handmade-c-toolchains.nix).toolchains);
  selected = if scope == "all" then versions else builtins.filter (v: v == scope) versions;
  known = import ./qualified-host-closures.nix;
  rows = map (version: let
    tool = { kind = "patched-lld"; inherit version; };
    key = (import ./patched-llvm.nix { inherit tool; }).key;
    source = if reuseQualified then known.${key} or null else null;
  in { inherit version tool key; sourceRun = if source == null then "" else source.run; sourceCommit = if source == null then "" else source.commit; }) selected;
  packages = builtins.filter (r: r.sourceRun == "") rows;
in
assert selected != [];
{
  packageMatrix.include = if packages == [] then [ { key = "none"; tool = {}; } ] else packages;
  matrix.include = builtins.concatLists (map (r: map (replica: r // { inherit replica; }) [ 1 2 ]) rows);
  compare.include = map (r: { inherit (r) version; }) rows;
  packageCount = builtins.length packages;
}
