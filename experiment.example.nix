# Focused experiment example, not permanent linker variants or routine scopes.
let
  # Test the native alternatives across the pinned release catalog.
  versions = builtins.attrNames (import ./ci/sources.nix).llvmReleases;
  # Native -headerpad takes hexadecimal bytes. The original patch's
  # default reservation is 32 (device), 80 (Intel simulator), 48 (ARM64 simulator).
  targets = {
    device = { pad = "20"; alignment = []; };
    simulator = { pad = "50"; alignment = [ "-sectalign" "__TEXT" "__stubs" "2" ]; };
    simulator-arm64 = { pad = "30"; alignment = []; };
  };
  variants = linker: target: config: {
    "${linker}-native-header-${target}" = {
      remove = [ "header-reservation" ]; flags = [ "-headerpad" config.pad ];
    };
    "${linker}-native-stubs-${target}" = {
      remove = [ "stub-alignment" ]; flags = config.alignment;
    };
    "${linker}-native-layout-${target}" = {
      remove = [ "header-reservation" "stub-alignment" ];
      flags = [ "-headerpad" config.pad ] ++ config.alignment;
    };
  };
in {
  name = "llvm-native-layout";
  hypothesis = "Can native header padding and section alignment replace the two local layout patches independently and together?";
  isolation = builtins.concatMap (version: let linker = "llvm" + version; in
    map (target: {
      apps = [ "minimal" "handmade" ];
      targets = [ target ]; hosts = [ "linux" ];
      sdks = [ "scalino-ios" ];
      compilers = [ ("llvm" + version + "-clang") ];
      linkers = [ linker ] ++ builtins.attrNames (variants linker target targets.${target});
    }) (builtins.attrNames targets)
  ) versions;
  components = base: {
    linkers = builtins.foldl' (acc: version: let
      linker = "llvm" + version;
      original = base.linkers.${linker};
      selected = builtins.foldl' (rows: target:
        rows // variants linker target targets.${target}) {} (builtins.attrNames targets);
    in acc // builtins.mapAttrs (_: variant: original // {
      patches = builtins.filter (p: !(builtins.elem p
        (map (name: "patches/llvm-" + name + ".patch") variant.remove))) original.patches;
      linkFlags = original.linkFlags ++ variant.flags;
    }) selected) {} versions;
  };
}
