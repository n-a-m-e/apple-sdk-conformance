# One pinned LLVM version selector for the historical compiler and linker sweeps.
{ scope ? "all" }:
let
  all = map (t: t.version) (builtins.filter (t: t.kind == "lld") (import ../handmade-c-toolchains.nix).toolchains);
  selected = if scope == "all" then all else builtins.filter (v: v == scope) all;
in
assert selected != [];
selected
