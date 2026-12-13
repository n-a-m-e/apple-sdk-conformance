# Validate immutable input identities and component contracts.
let
  registry = import ./registry.nix {};
  sources = import ./sources.nix;
  narLock = import ./check-lock.nix;
  rejects = components: !(builtins.tryEval (builtins.deepSeq
    (import ./registry.nix { experiment = { inherit components; }; }) true)).success;
in
assert builtins.deepSeq registry true;
# Unknown families and colliding identities must never be silently ignored.
assert rejects (_: { unknown = {}; });
assert rejects (_: { apps = {}; });
assert rejects (base: { linkers.llvm22 = base.linkers.llvm22; });
assert rejects (base: { linkers."llvm22-clang" = base.linkers.llvm22; });
assert builtins.deepSeq narLock true;
assert builtins.all (a: !(a ? sourceKey) || builtins.hasAttr a.sourceKey sources.flakeInputs)
  (builtins.attrValues registry.apps ++ builtins.attrValues registry.linkers
    ++ map (d: d.assembly or {}) (builtins.attrValues registry.sdks));
assert builtins.all (d: (d.host == "linux") == (d ? assembly)
  && (!(d ? assets) || builtins.attrNames d.assets == builtins.sort builtins.lessThan d.targets)
  && (!(d ? assembly && d.assembly ? triples)
    || builtins.attrNames d.assembly.triples == builtins.sort builtins.lessThan d.targets)
  && (!(d ? assembly && d.assembly.kind == "make")
    || (builtins.attrNames d.assembly.builds == builtins.sort builtins.lessThan d.targets
      && d.assembly.tools != []
      && builtins.all (b: b.buildFlags != [] && b.layout != {})
        (builtins.attrValues d.assembly.builds))))
  (builtins.attrValues registry.sdks);
# Verification metadata cannot be silently ignored by the archive assembler.
assert builtins.all (d:
  let a = d.assembly or {}; in
  (a.kind or null) != "archive" ||
  (let assets = if d ? asset then [ d.asset ] else builtins.attrValues d.assets;
   in builtins.all (asset:
     (asset ? spec) == (a ? verifier) && (asset ? manifest) == (a ? verifier)
   ) assets
   && (!(a ? verifier) || (a ? sourceKey && a.root != ""
     && builtins.match "[A-Za-z0-9_./-]+" a.verifier != null
     && builtins.match "(.*[/])?[.][.](/.*)?" a.verifier == null)))
) (builtins.attrValues registry.sdks);
# Both original trees and selected layouts accept the same pinned sources.
assert builtins.all (d: let a = d.assembly; in
  !(d ? assembly) || !(builtins.elem a.kind [ "tree" "layout" ]) ||
  (builtins.length (builtins.filter (key: builtins.hasAttr key a)
      [ "distribution" "nixpkgs" "sourceKey" ]) == 1
    && (!(a ? distribution) || (!(a ? package) && builtins.hasAttr a.distribution sources.distributions))
    && (!(a ? nixpkgs) || (a ? package && builtins.hasAttr a.nixpkgs sources.flakeInputs))
    && (if a.kind == "layout" then a.layout != {} else builtins.isString a.root))
) (builtins.attrValues registry.sdks);
assert builtins.all (p: builtins.match "[0-9a-f]{40}" p.rev != null) (builtins.attrValues sources.lock.git);
assert builtins.all (d: !(d ? package) || builtins.hasAttr d.nixpkgs sources.flakeInputs)
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers);
assert builtins.all (v: builtins.hasAttr (sources.llvmNixpkgs v) sources.flakeInputs)
  (builtins.attrNames sources.llvmReleases);
assert builtins.all (d: !(builtins.elem "linux" d.hosts) || d ? package || d ? sourceKey)
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers);
assert builtins.all (d: d.compileSteps != [] && builtins.all
  (argv: argv != [] && builtins.all builtins.isString argv) d.compileSteps) (builtins.attrValues registry.compilers);
assert builtins.all (d: d.linkCommand != [] && builtins.all builtins.isString d.linkCommand) (builtins.attrValues registry.linkers);
assert builtins.all (d: builtins.isBool (d.packagingPatches or true))
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers);
{ inherit narLock; }
