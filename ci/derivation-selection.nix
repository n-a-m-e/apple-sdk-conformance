# Report-only mapping from changed exact derivation identities to existing scopes.
# Never suppress normal smoke jobs or grant qualification from a cache hit.
{ comparison }:
let
  rules = {
    "sdk.scalino-aarch64" = [{ family = "retarget"; scope = "scalino-arm"; }];
    "sdk.scalino-x86_64" = [{ family = "retarget"; scope = "all"; reviewOnly = true; }];
    "sdk.puredarwin" = [{ family = "retarget"; scope = "unresolved"; }];
    "sdk.darling-nix" = [{ family = "retarget"; scope = "darling"; reviewOnly = true; }];
    "sdk.ravynos" = [{ family = "retarget"; scope = "ravynos-recovery"; }];
    "sdk.isim" = [{ family = "minimal"; scope = "isim"; } { family = "minimal"; scope = "isim-device"; reviewOnly = true; }];
    "sdk.touchhle" = [{ family = "minimal"; scope = "touchhle"; }];
    "sdk.minidarwin-arm64-retargeted" = [{ family = "retarget"; scope = "new-releases"; }];
    "sdk.minidarwin-x86_64-retargeted" = [{ family = "retarget"; scope = "new-releases"; }];
    "sdk.minidarwin-arm64" = [{ family = "retarget"; scope = "new-releases"; }];
    "sdk.minidarwin-x86_64" = [{ family = "retarget"; scope = "new-releases"; }];
    "host.llvm18-layout" = [{ family = "linker"; scope = "modern-multi"; reviewOnly = true; }];
    "host.llvm22-layout" = [{ family = "linker"; scope = "modern-multi"; reviewOnly = true; }];
    "host.llvm23-layout" = [{ family = "linker"; scope = "tinygo"; } { family = "clean-link"; scope = "modern"; }];
    "host.classic" = [{ family = "clean-link"; scope = "classic"; }];
    "host.current" = [{ family = "current-cctools"; scope = "diagnostic"; }];
    "host.tapi" = [{ family = "clean-link"; scope = "classic"; } { family = "current-cctools"; scope = "diagnostic"; }];
    "host.dispatch" = [{ family = "clean-link"; scope = "classic"; } { family = "current-cctools"; scope = "diagnostic"; }];
  };
  changes = builtins.filter (r: r.state != "unchanged") comparison.changes;
  unknown = builtins.filter (r: !(builtins.hasAttr r.id rules) || r.state == "unresolved" || r.state == "removed") changes;
  selections = builtins.concatLists (map (r: rules.${r.id} or []) changes);
  unique = builtins.attrValues (builtins.listToAttrs (map (r: { name = r.family + ":" + r.scope; value = r; }) selections));
in {
  mode = "report-only";
  complete = comparison.complete && unknown == [];
  inherit unknown;
  recommended = if comparison.complete && unknown == [] then unique else [];
  retainExistingSelection = true;
}
