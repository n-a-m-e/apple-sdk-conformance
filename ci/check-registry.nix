# Validate immutable input identities and component contracts.
let
  registry = import ./registry.nix {};
  sources = import ./sources.nix;
  narLock = import ./check-lock.nix;
in
assert builtins.deepSeq registry true;
assert builtins.deepSeq narLock true;
assert builtins.all (a: !(a ? sourceKey) || builtins.hasAttr a.sourceKey sources.flakeInputs)
  (builtins.attrValues registry.apps ++ builtins.attrValues registry.linkers
    ++ map (d: d.assembly or {}) (builtins.attrValues registry.sdks));
assert builtins.all (d: (d.host == "linux") == (d ? assembly) && !(d ? kind)
  && (!(d ? assets) || builtins.attrNames d.assets == builtins.sort builtins.lessThan d.targets)
  && (!(d ? assembly && d.assembly ? triples)
    || builtins.attrNames d.assembly.triples == builtins.sort builtins.lessThan d.targets)
  && (!(d ? assembly && d.assembly.kind == "make")
    || (builtins.attrNames d.assembly.builds == builtins.sort builtins.lessThan d.targets
      && d.assembly.tools != []
      && builtins.all (b: b.buildFlags != [] && b.layout != {})
        (builtins.attrValues d.assembly.builds))))
  (builtins.attrValues registry.sdks);
assert builtins.all (d: !(d ? assembly) || d.assembly.kind != "tree"
  || d.assembly ? sourceKey || d.assembly ? nixpkgs
  || builtins.hasAttr d.assembly.package sources.distributions) (builtins.attrValues registry.sdks);
assert builtins.all (d: !(d ? assembly) || d.assembly.kind != "source-layout"
  || (d.assembly ? sourceKey) != (d.assembly ? nixpkgs)
  && (!(d.assembly ? nixpkgs) || (d.assembly ? package
    && builtins.hasAttr d.assembly.nixpkgs sources.flakeInputs))
  && d.assembly.layout != {}) (builtins.attrValues registry.sdks);
assert builtins.all (p: builtins.match "[0-9a-f]{40}" p.rev != null) (builtins.attrValues sources.lock.git);
assert builtins.all (d: !(d ? package) || builtins.hasAttr d.nixpkgs sources.flakeInputs)
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers);
assert builtins.all (v: builtins.hasAttr (sources.llvmNixpkgs v) sources.flakeInputs)
  (builtins.attrNames sources.llvmReleases);
assert builtins.all (d: !(builtins.elem "linux" d.hosts) || d ? package || d ? sourceKey)
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers);
assert builtins.all (d: d.compileSteps != [] && builtins.all
  (argv: argv != [] && builtins.all builtins.isString argv) d.compileSteps
  && !(d ? compileArguments)) (builtins.attrValues registry.compilers);
assert builtins.all (d: d.linkCommand != [] && builtins.all builtins.isString d.linkCommand
  && !(d ? linkArguments)) (builtins.attrValues registry.linkers);
assert builtins.all (name: !(builtins.hasAttr name registry.linkers)) (builtins.attrNames registry.compilers);
assert builtins.all (d: builtins.isBool d.packagingPatches)
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers ++ builtins.attrValues registry.sdks);
{ inherit narLock; }
