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
in { matrix.include = original ++ matching; }
