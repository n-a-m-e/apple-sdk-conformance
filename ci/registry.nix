{ experiment ? import ./experiment.nix }:
let
  base = {
    sdks = (import ../sdks.nix).candidates;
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
      runtime = definition.runtime or {};
    in
    assert builtins.all (p: builtins.match "https://.+" p.url != null && builtins.match "sha256-.+" p.hash != null) upstreamPatches;
    # Do not allow arbitrary environment variables in worker commands.
    assert builtins.all (key: builtins.match "CG_[A-Z0-9_]+" key != null
      && builtins.match "[0-9]+" runtime.${key} != null) (builtins.attrNames runtime);
    definition // { inherit patches upstreamPatches runtime; }
      // (if family == "sdks" then {
        baseStage = definition.stage;
        stage = if patches != [] || upstreamPatches != [] then "patched" else definition.stage;
      } else {});
  merge = family: defs:
    let additions = extra.${family} or {}; in
    assert builtins.all (name: builtins.match "[a-z0-9][a-z0-9-]*" name != null
      && !(builtins.hasAttr name defs)
      && (additions.${name}.host or "linux") == "linux"
      && !(builtins.elem (additions.${name}.kind or "") [ "native" "installed" "xcrun" ]))
      (builtins.attrNames additions);
    builtins.mapAttrs (_: normalize family) (defs // additions);
in {
  inherit (base) apps;
  sdks = merge "sdks" base.sdks;
  compilers = merge "compilers" base.compilers;
  linkers = merge "linkers" base.linkers;
}
