# Preserve the five cross-version controls and add matching-release regressions.
let
  pins = import ./qualified-host-closures.nix;
  tests = builtins.fromJSON (builtins.readFile ./upstream-macho-tests.json);
  row = variant: version: profile: suite:
    let pin = pins."llvm${version}-layout" or {};
    in { inherit variant version profile suite;
      sourceRun = if variant == "patched" then pin.run else "";
      sourceCommit = if variant == "patched" then pin.commit else "";
      suffix = if suite == "cross18" then "" else "-matching";
    };
  original = [ (row "upstream" "18" "default" "cross18") (row "patched" "18" "default" "cross18") (row "patched" "18" "layout" "cross18") (row "patched" "22" "layout" "cross18") (row "patched" "23" "layout" "cross18") ];
  matching = builtins.concatLists (map (v: [ (row "upstream" v "default" "matching") (row "patched" v "layout" "matching") ]) (builtins.attrNames tests.matching));
  extra = map (family:
    let pin = pins."llvm22-${family}";
    in (row "patched" "22" "layout" "matching") // {
      sourceRun = pin.run;
      sourceCommit = pin.commit;
      suffix = "-matching-${family}";
      tool = { kind = "patched-lld"; version = "22"; skipOpportunisticBinder = true; } // (if family == "align2" then { alignX86Stubs = true; } else {});
    }) [ "binder" "align2" ];
in { matrix.include = original ++ matching ++ extra; focused.include = extra; }
