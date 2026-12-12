# Explicit scope selections, independent of the number of registered linker variants.
let
  common = versions: map (version: { linker = "llvm" + version; }) versions;
  matching = versions: builtins.concatMap (version: map (suffix: {
    linker = "llvm" + version + suffix;
    suite = "matching";
  }) [ "" "-upstream" ]) versions;
in {
  smoke = [];
  full = common [ "22" ] ++ matching [ "22" ];
  experimental = common [ "17" "18" "19" "20" "21" "23" ] ++ matching [ "23" ] ++ [{ linker = "cctools"; }];
}
