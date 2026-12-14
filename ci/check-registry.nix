# Validate immutable input identities and component contracts.
let
  registry = import ./registry.nix {};
  sources = import ./sources.nix;
  tools = builtins.attrValues (registry.compilers // registry.linkers);
  narLock = import ./check-lock.nix;
  rejects = components: !(builtins.tryEval (builtins.deepSeq
    (import ./registry.nix { experiment = { inherit components; }; }) true)).success;
in
assert builtins.deepSeq registry true;
# Unknown families and colliding identities must never be silently ignored.
assert rejects (_: { unknown = {}; });
assert rejects (base: { apps.handmade = base.apps.handmade; });
assert rejects (base: { apps.unlocked = base.apps.handmade // { sourceKey = "unknown"; }; });
assert rejects (base: { apps.package-source = base.apps.handmade // { sourceKey = "nixpkgs"; }; });
assert rejects (base: { apps.arbitrary-builder = base.apps.handmade // { kind = "custom"; }; });
assert rejects (base: { apps.unsafe-leaf = base.apps.handmade // { leaf = "../outside"; }; });
assert rejects (base: { apps.local-source = base.apps.minimal; });
assert rejects (base: { linkers.mold = base.linkers.mold; });
assert rejects (base: { linkers.apple-clang = base.linkers.mold; });
# Extensions cannot create installed Apple tools or pretend to be installed SDKs.
assert rejects (base: { compilers.installed-control = base.compilers.apple-clang; });
assert rejects (base: { compilers.invalid-companions =
  base.compilers."llvm${sources.newestLLVM}-clang" // { llvmToolsVersion = "unregistered"; }; });
assert rejects (base: { compilers.invalid-architecture =
  base.compilers.nasm // { architectures = [ "unknown" ]; }; });
assert rejects (base: { compilers.empty-architectures =
  base.compilers.nasm // { architectures = []; }; });
assert rejects (base: { sdks.installed-control = base.sdks.apple; });
assert builtins.deepSeq narLock true;
assert let
  versions = builtins.attrNames sources.llvmReleases;
in builtins.all (v:
  let cc = registry.compilers."llvm${v}-clang";
      ld = registry.linkers."llvm${v}-upstream";
      matches = d: name: let pin = sources.llvmPackage v name;
        in builtins.intersectAttrs pin d == pin;
  in cc.hosts == [ "linux" "macos" ] && ld.hosts == cc.hosts
    && cc.llvmToolsVersion == v
    && matches cc "clang-unwrapped" && matches ld "lld"
) versions;
# Source-only staging and archive extraction are available on both hosts.
# No independent SDK alias or archive-only host restriction is necessary.
assert builtins.all (d: let a = d.assembly or {}; in
  !((a.kind or null) == "archive"
    || (builtins.elem (a.kind or null) [ "tree" "layout" ]
      && a ? sourceKey && !(a ? package || a ? distribution)))
  || d.hosts == [ "linux" "macos" ]) (builtins.attrValues (import ../sdks.nix));
assert builtins.all (version:
  let d = registry.linkers.${"zig" + version + "-native"};
      pin = sources.zigReleases.${version};
  in d.executable == "zig" && d.package == pin.package
    && d.nixpkgs == pin.nixpkgs && d.release == pin.release
) (builtins.attrNames sources.zigReleases);
# Every header-bearing Zig release resolves to its original package pin.
assert builtins.all (version:
  let a = registry.sdks.${sources.zigSDKName version}.assembly;
      pin = sources.zigReleases.${version};
  in builtins.intersectAttrs { package = null; nixpkgs = null; release = null; } a
    == builtins.intersectAttrs { package = null; nixpkgs = null; release = null; } pin
    && a.layout."usr/include" == "lib/zig/libc/include/" + pin.headers
) sources.zigSDKVersions;
assert builtins.all (a: !(a ? sourceKey) || builtins.hasAttr a.sourceKey sources.flakeInputs)
  (builtins.attrValues registry.apps ++ builtins.attrValues registry.linkers
    ++ map (d: d.assembly or {}) (builtins.attrValues registry.sdks));
assert builtins.all (d:
  let
    a = d.assembly or {};
    targets = builtins.sort builtins.lessThan d.targets;
    maps = builtins.attrValues (builtins.intersectAttrs { assets = null; } d)
      ++ builtins.attrValues (builtins.intersectAttrs { triples = null; builds = null; } a);
  in d.hosts != []
  && builtins.all (host: builtins.elem host [ "linux" "macos" ]) d.hosts
  && (!(builtins.elem "linux" d.hosts) || d ? assembly)
  && (!(a ? distribution) || d.hosts == [ "linux" ])
  && builtins.all (m: builtins.attrNames m == targets) maps
  && ((a.kind or null) != "make" || (a.tools != []
    && builtins.all (tool: tool ? package && builtins.hasAttr tool.nixpkgs sources.flakeInputs) a.tools
    && builtins.all (b: b.buildFlags != [] && b.layout != {}) (builtins.attrValues a.builds))))
  (builtins.attrValues registry.sdks);
# Prepared controls must inherit every original SDK input and declare only
# the selected transformations. Never count them as independent SDKs.
assert builtins.all (d: let p = d.stubPreparation; in
  !(d ? stubPreparation) || (builtins.hasAttr p.base registry.sdks
    && !(registry.sdks.${p.base} ? stubPreparation)
    && builtins.removeAttrs d [ "stubPreparation" ] == registry.sdks.${p.base}
    && builtins.elem (builtins.attrNames p) [ [ "base" ] [ "base" "versions" ] ]
    && (!(p ? versions) || (builtins.length p.versions == 2
      && builtins.all (v: builtins.match "[0-9]+[.][0-9]+[.][0-9]+" v != null) p.versions)))
) (builtins.attrValues registry.sdks);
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
assert builtins.all (d: (!(d ? package) || builtins.hasAttr d.nixpkgs sources.flakeInputs)
  && (!(builtins.elem "linux" d.hosts) || d ? package || d ? sourceKey)
  && builtins.isBool (d.packagingPatches or true)
  && builtins.all (args: builtins.isList args && args != []
    && builtins.all builtins.isString args)
    (builtins.attrValues (builtins.intersectAttrs { versionArgs = null; driverProbeArgs = null; } d))) tools;
assert builtins.all (v: builtins.hasAttr (sources.llvmPackage v "llvm").nixpkgs sources.flakeInputs)
  (builtins.attrNames sources.llvmReleases);
assert builtins.all (v: builtins.hasAttr v sources.llvmReleases)
  (builtins.attrValues sources.lock.buildLLVM);
assert builtins.all (d: d.compileSteps != [] && builtins.all
  (argv: argv != [] && builtins.all builtins.isString argv) d.compileSteps) (builtins.attrValues registry.compilers);
assert builtins.all (d: d.linkCommand != [] && builtins.all builtins.isString d.linkCommand
  && (!(d ? clangLinkInterface) || builtins.elem d.clangLinkInterface [ "darwin" "driver" ]))
  (builtins.attrValues registry.linkers);
{ inherit narLock; }
