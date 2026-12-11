{ experiment ? import ./experiment.nix }:
let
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
  variants = family: defs:
    let extra = if experiment == null then {} else (experiment.variants or {}).${family} or {};
    in assert builtins.all (n: validName n && !(builtins.hasAttr n defs)) (builtins.attrNames extra);
    defs // builtins.mapAttrs (n: v:
      let original = defs.${v.base};
          patches = map localPatch (v.patches or []);
          upstreamPatches = map remotePatch (v.upstreamPatches or []);
      in assert builtins.all (k: builtins.elem k [ "base" "patches" "upstreamPatches" ]) (builtins.attrNames v);
      assert (original.host or "linux") == "linux" && (original.kind or "") != "native" && (original.kind or "") != "xcrun";
      assert patches != [] || upstreamPatches != [];
      original // {
        inherit patches upstreamPatches;
        variantOf = v.base;
      } // (if family == "sdks" then { stage = "patched"; baseStage = original.stage; } else { hosts = [ "linux" ]; })
    ) extra;
in
assert experiment == null || (experiment.schema == 1 && validName experiment.name
  && builtins.all (k: builtins.elem k [ "schema" "name" "hypothesis" "cases" "regressions" "variants" ]) (builtins.attrNames experiment)
  && builtins.isString experiment.hypothesis && experiment.hypothesis != ""
  && builtins.all (k: builtins.elem k [ "sdks" "compilers" "linkers" ]) (builtins.attrNames (experiment.variants or {})));
{
  inherit (base) apps;
  sdks = variants "sdks" base.sdks;
  compilers = variants "compilers" base.compilers;
  linkers = variants "linkers" base.linkers;
}
