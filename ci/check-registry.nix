# Only immutable input identities and the unmodified controls need extra checks.
let
  registry = import ./registry.nix {};
  permanent = import ./registry.nix { experiment = null; };
  sources = import ./sources.nix;
  upstream = permanent.linkers.llvm22-upstream;
  pristine = permanent.linkers.llvm22-pristine;
  narLock = import ./check-lock.nix;
in
assert builtins.deepSeq registry true;
assert builtins.deepSeq narLock true;
assert builtins.all (p: builtins.match "[0-9a-f]{40}" p.rev != null) (builtins.attrValues sources.lock.git);
assert upstream.patches == [] && upstream.runtime == {};
assert pristine.patches == [] && pristine.runtime == {} && pristine.packagingPatches == false;
{ inherit narLock; }
