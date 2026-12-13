# Focused experiment example, not permanent linker variants or routine scopes.
let
  # Native -headerpad takes hexadecimal bytes. The original patch's
  # default reservation is 32 (device), 80 (Intel simulator), 48 (ARM64 simulator).
  targets = {
    device = { pad = "20"; alignment = []; };
    simulator = { pad = "50"; alignment = [ "-sectalign" "__TEXT" "__stubs" "2" ]; };
    simulator-arm64 = { pad = "30"; alignment = []; };
  };
  variants = target: config: {
    "llvm22-native-header-${target}" = {
      remove = [ "header-reservation" ]; flags = [ "-headerpad" config.pad ];
    };
    "llvm22-native-stubs-${target}" = {
      remove = [ "stub-alignment" ]; flags = config.alignment;
    };
    "llvm22-native-layout-${target}" = {
      remove = [ "header-reservation" "stub-alignment" ];
      flags = [ "-headerpad" config.pad ] ++ config.alignment;
    };
  };
in {
  name = "llvm-native-layout";
  hypothesis = "Can native header padding and section alignment replace the two local layout patches independently and together?";
  applications = map (target: {
    apps = [ "minimal" "handmade" ];
    targets = [ target ];
    sdks = [ "scalino-ios" ];
    compilers = [ "llvm22-clang" ];
    linkers = [ "llvm22" ] ++ builtins.attrNames (variants target targets.${target});
  }) (builtins.attrNames targets);
  components = base: {
    linkers = builtins.mapAttrs (_: variant: base.linkers.llvm22 // {
      patches = builtins.filter (p: !(builtins.elem p
        (map (name: "patches/llvm-" + name + ".patch") variant.remove)))
        base.linkers.llvm22.patches;
      linkFlags = base.linkers.llvm22.linkFlags ++ variant.flags;
    }) (builtins.foldl' (acc: target: acc // variants target targets.${target})
      {} (builtins.attrNames targets));
  };
}
