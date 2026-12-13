{ experiment ? import ./experiment.nix }:
let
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
  normalize = family: definition:
    let
      patches = map localPatch (definition.patches or []);
      upstreamPatches = definition.upstreamPatches or [];
    in
    assert builtins.all (p: builtins.match "https://.+" p.url != null && builtins.match "sha256-.+" p.hash != null) upstreamPatches;
    (if family == "sdks" then {} else { packageAttrs = {}; packagingPatches = true; }) //
    (if family == "compilers" then { targetVariables = {}; } else {})
    // definition // { inherit patches upstreamPatches; };
  merge = family: defs:
    let additions = extra.${family} or {}; in
    assert builtins.all (name: builtins.match "[a-z0-9][a-z0-9-]*" name != null
      && !(builtins.hasAttr name defs)
      && (additions.${name}.host or "linux") == "linux"
      && (additions.${name}.hosts or [ "linux" ]) == [ "linux" ])
      (builtins.attrNames additions);
    builtins.mapAttrs (_: normalize family) (defs // additions);
in {
  inherit (base) apps;
} // builtins.mapAttrs merge (builtins.removeAttrs base [ "apps" ])
