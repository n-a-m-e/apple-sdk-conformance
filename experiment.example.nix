# Copy to experiment.nix only on a deliberately selected experiment/<topic> branch.
# Structural validation also resolves this example; it is not a routine scenario.
let
  header = "patches/llvm-22-header-reservation.patch";
  stub = "patches/llvm-22-stub-alignment.patch";
  padding = { device = "20"; simulator = "50"; simulator-arm64 = "30"; };
  variants = {
    header = [ header ];
    stub = [ stub ];
    both = [ header stub ];
  };
  variant = target: mode: "llvm22-native-" + mode + "-" + target;
  targets = builtins.attrNames padding;
  modes = builtins.attrNames variants;
in {
  name = "llvm-native-layout";
  hypothesis = "Can native LLD options replace each LLVM 22 layout patch separately and together?";
  applications = map (target: {
    apps = [ "minimal" "handmade" ];
    targets = [ target ];
    sdks = [ "scalino-ios" ];
    compilers = [ "llvm22-clang" ];
    linkers = [ "llvm22" ] ++ map (variant target) modes;
  }) targets;
  components = base: {
    linkers = builtins.listToAttrs (builtins.concatMap (target: map (mode: {
      name = variant target mode;
      value = base.linkers.llvm22 // {
        patches = builtins.filter (p: !(builtins.elem p variants.${mode})) base.linkers.llvm22.patches;
        linkFlags = base.linkers.llvm22.linkFlags
          ++ (if builtins.elem header variants.${mode} then [ "-headerpad" padding.${target} ] else [])
          ++ (if builtins.elem stub variants.${mode} && target == "simulator"
            then [ "-sectalign" "__TEXT" "__stubs" "2" ] else []);
      };
    }) modes) targets);
  };
}
