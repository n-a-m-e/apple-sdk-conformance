# Only immutable input identities and the unmodified controls need extra checks.
let
  registry = import ./registry.nix {};
  permanent = import ./registry.nix { experiment = null; };
  sources = import ./sources.nix;
  controls = builtins.filter (name: builtins.match ".+-(upstream|pristine)" name != null)
    (builtins.attrNames permanent.linkers);
  narLock = import ./check-lock.nix;
in
assert builtins.deepSeq registry true;
assert builtins.deepSeq narLock true;
assert builtins.all (a: !(a ? sourceKey) || builtins.hasAttr a.sourceKey sources.flakeInputs)
  (builtins.attrValues registry.apps ++ builtins.attrValues registry.linkers
    ++ map (d: d.assembly or {}) (builtins.attrValues registry.sdks));
assert builtins.all (d: (d.host == "linux") == (d ? assembly) && !(d ? kind)
  && builtins.elem d.retargetMethod [ "none" "stubs" "build" ]
  && (d.retargetMethod != "build" || (d ? assembly && d.assembly ? triples))
  && (!(d ? assets) || builtins.attrNames d.assets == builtins.sort builtins.lessThan d.targets)
  && (!(d ? assembly && d.assembly ? triples)
    || builtins.attrNames d.assembly.triples == builtins.sort builtins.lessThan d.targets))
  (builtins.attrValues registry.sdks);
assert builtins.all (d: !(d ? assembly) || d.assembly.kind != "package-tree"
  || builtins.hasAttr d.assembly.package sources.distributions) (builtins.attrValues registry.sdks);
assert builtins.all (p: builtins.match "[0-9a-f]{40}" p.rev != null) (builtins.attrValues sources.lock.git);
assert builtins.all (d: !(d ? package) || builtins.hasAttr d.nixpkgs sources.flakeInputs)
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers);
assert builtins.all (v: builtins.hasAttr (sources.llvmNixpkgs v) sources.flakeInputs)
  (builtins.attrNames sources.llvmReleases);
assert builtins.all (d: !(builtins.elem "linux" d.hosts) || d ? package || d ? sourceKey)
  (builtins.attrValues registry.compilers ++ builtins.attrValues registry.linkers);
assert builtins.all (name: !(builtins.hasAttr name registry.linkers)) (builtins.attrNames registry.compilers);
assert builtins.all (name: let d = permanent.linkers.${name}; in
  d.patches == [] && d.upstreamPatches == []
  && (builtins.match ".+-pristine" name == null || d.packagingPatches == false)) controls;
{ inherit narLock; }
