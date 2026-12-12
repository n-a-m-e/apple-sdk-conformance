{ experiment ? import ./experiment.nix }:
let
  compatibility = import ./compatibility.nix;
  base = {
    sdks = (import ../sdks.nix).candidates;
    compilers = import ./compilers.nix;
    linkers = import ./linkers.nix;
    apps = import ./apps.nix;
  };
  validName = n: builtins.match "[a-z0-9][a-z0-9-]*" n != null;
  localPatch = p:
    assert builtins.isString p && builtins.match "patches/[A-Za-z0-9._/-]+[.]patch" p != null;
    assert !(builtins.elem ".." (builtins.filter builtins.isString (builtins.split "/" p)));
    { path = p; sha256 = builtins.hashFile "sha256" (../. + "/${p}"); };
  remotePatch = p:
    assert builtins.attrNames p == [ "hash" "url" ];
    assert builtins.match "https://.+" p.url != null && builtins.match "sha256-.+" p.hash != null;
    p;
  resolve = family: definition: variant:
    let
      v = if variant == null then {} else variant;
      features = if family == "linkers" then compatibility.resolve definition (v.compatibility or (definition.compatibility or (compatibility.defaults definition))) else { names = []; paths = []; };
      runtime = compatibility.runtime features.names (v.runtime or (if v ? compatibility then null else (definition.runtime or null)));
      options = import ./build-options.nix { inherit family definition; options = (definition.buildOptions or {}) // (v.buildOptions or {}); };
      patches = map localPatch (features.paths ++ (v.patches or []));
      upstreamPatches = map remotePatch (v.upstreamPatches or []);
      synthetic = builtins.elem "synthetic-metadata" features.names;
      result = definition // { inherit patches upstreamPatches runtime; compatibility = features.names; buildOptions = options; }
        // (if family == "linkers" then { identity = if synthetic then "synthetic" else if definition.kind == "mold" then "genuine" else definition.identity; } else {})
        // (if family == "sdks" then {
          baseStage = if options.retarget or (definition.stage == "retargeted") then "retargeted" else "original";
          stage = if patches != [] || upstreamPatches != [] then "patched" else if options.retarget or (definition.stage == "retargeted") then "retargeted" else "original";
        } else {});
    in
    assert builtins.all (k: builtins.elem k [ "base" "patches" "upstreamPatches" "compatibility" "runtime" "buildOptions" ]) (builtins.attrNames v);
    assert family == "linkers" || !(v ? compatibility || v ? runtime);
    assert family != "linkers" || definition.kind == "lld" || !(v ? runtime);
    assert builtins.length upstreamPatches == builtins.length (builtins.attrNames (builtins.listToAttrs (map (p: { name = p.url; value = true; }) upstreamPatches)));
    assert builtins.length patches == builtins.length (builtins.attrNames (builtins.listToAttrs (map (p: { name = p.path; value = true; }) patches)));
    result;
  variants = family: defs:
    let extra = if experiment == null then {} else (experiment.variants or {}).${family} or {};
    in assert builtins.all (n: validName n && !(builtins.hasAttr n defs)) (builtins.attrNames extra);
    builtins.mapAttrs (_: d: resolve family d null) defs // builtins.mapAttrs (n: v:
      let original = defs.${v.base};
          changed = resolve family original v;
      in
      assert (original.host or "linux") == "linux" && (original.kind or "") != "native" && (original.kind or "") != "xcrun" && (original.kind or "") != "installed";
      assert changed != resolve family original null;
      changed // { variantOf = v.base; focusedOnly = true; } // (if family == "sdks" then {} else { hosts = [ "linux" ]; })
    ) extra;
in
assert experiment == null || (experiment.schema == 1 && validName experiment.name
  && builtins.all (k: builtins.elem k [ "schema" "name" "hypothesis" "cases" "regressions" "compilerSuites" "variants" "comparisons" "cacheBackend" "cacheProof" ]) (builtins.attrNames experiment)
  && builtins.isString experiment.hypothesis && experiment.hypothesis != ""
  && builtins.all (k: builtins.elem k [ "sdks" "compilers" "linkers" ]) (builtins.attrNames (experiment.variants or {})));
{
  inherit (base) apps;
  sdks = variants "sdks" base.sdks;
  compilers = variants "compilers" base.compilers;
  linkers = variants "linkers" base.linkers;
}
