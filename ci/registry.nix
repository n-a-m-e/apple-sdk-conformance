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
  normalize = definition:
    let
      patches = map localPatch (definition.patches or []);
      upstreamPatches = definition.upstreamPatches or [];
    in
    assert builtins.all (p: builtins.match "https://.+" p.url != null && builtins.match "sha256-.+" p.hash != null) upstreamPatches;
    assert !(definition ? llvmToolsVersion)
      || (builtins.isString definition.llvmToolsVersion
        && builtins.hasAttr definition.llvmToolsVersion sources.llvmReleases);
    definition // { inherit patches upstreamPatches; };
  extendable = builtins.removeAttrs base [ "apps" ];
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
      && publicComponent family additions.${name})
      (builtins.attrNames additions);
    builtins.mapAttrs (_: normalize) (defs // additions);
  resolved = { inherit (base) apps; } // builtins.mapAttrs merge extendable;
in
assert builtins.attrNames (builtins.intersectAttrs extendable extra) == builtins.attrNames extra;
assert builtins.intersectAttrs resolved.compilers resolved.linkers == {};
resolved
