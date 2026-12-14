{ experiment ? import ./experiment.nix }:
let
  sources = import ./sources.nix;
  base = {
    sdks = import ../sdks.nix;
    compilers = import ./compilers.nix;
    linkers = import ./linkers.nix;
    apps = import ./apps.nix;
  };
  # Experiments are reviewed Nix code, not a second configuration language.
  extra = if experiment == null then {} else (experiment.components or (_: {})) base;
  localPatch = path:
    assert builtins.match "patches/[A-Za-z0-9._/-]+[.]patch" path != null;
    assert builtins.match "(.*[/])?[.][.](/.*)?" path == null;
    { inherit path; sha256 = builtins.hashFile "sha256" (../. + "/${path}"); };
  targetArchitectures = map (triple: builtins.head (builtins.match "([^-]+)-.*" triple))
    (builtins.attrValues (import ../minimal-build-profiles.nix).handmade.targets);
  normalize = definition:
    let
      patches = map localPatch (definition.patches or []);
      upstreamPatches = definition.upstreamPatches or [];
    in
    assert builtins.all (p: builtins.match "https://.+" p.url != null && builtins.match "sha256-.+" p.hash != null) upstreamPatches;
    assert !(definition ? llvmToolsVersion)
      || (builtins.isString definition.llvmToolsVersion
        && builtins.hasAttr definition.llvmToolsVersion sources.llvmReleases);
    assert !(definition ? architectures) || (builtins.isList definition.architectures
      && definition.architectures != []
      && builtins.all (arch: builtins.elem arch targetArchitectures) definition.architectures);
    definition // { inherit patches upstreamPatches; };
  # Focused fixtures use the same worker routes and locked source inputs
  # as catalog fixtures; there is no experiment-specific builder.
  publicFixture = d:
    d ? sourceKey && builtins.hasAttr d.sourceKey sources.flakeInputs
    && !(sources.flakeInputs.${d.sourceKey}.flake or true)
    && builtins.elem d.kind [ "direct" "xcode-project" "compiler-suite" ]
    && (d.kind == "compiler-suite" || builtins.match "[A-Za-z0-9_+-][A-Za-z0-9_.+-]*" d.leaf != null);
  hosts = [ "linux" "macos" ];
  publicComponent = family: d:
    (if family == "sdks" then d ? assembly
      && (!(d.assembly ? distribution) || d.hosts == [ "linux" ])
    else d ? package || d ? sourceKey)
      && d.hosts != []
      && builtins.all (host: builtins.elem host hosts) d.hosts
      && builtins.length d.hosts == builtins.length (builtins.attrNames
        (builtins.listToAttrs (map (host: { name = host; value = true; }) d.hosts)));
  merge = family: defs:
    let additions = extra.${family} or {}; in
    assert builtins.intersectAttrs defs additions == {};
    assert builtins.all (name: builtins.match "[a-z0-9][a-z0-9-]*" name != null
      && (if family == "apps" then publicFixture additions.${name}
          else publicComponent family additions.${name}))
      (builtins.attrNames additions);
    if family == "apps" then defs // additions
    else builtins.mapAttrs (_: normalize) (defs // additions);
  resolved = builtins.mapAttrs merge base;
in
assert builtins.attrNames (builtins.intersectAttrs base extra) == builtins.attrNames extra;
assert builtins.intersectAttrs resolved.compilers resolved.linkers == {};
resolved
