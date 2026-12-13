# Focused experiment example, not a permanent linker variant or routine scope.
{
  name = "llvm-native-layout";
  hypothesis = "Can native section alignment replace the local stub-alignment patch?";
  applications = [{
    apps = [ "minimal" "handmade" ];
    targets = [ "simulator" ];
    sdks = [ "scalino-ios" ];
    compilers = [ "llvm22-clang" ];
    linkers = [ "llvm22" "llvm22-native-alignment" ];
  }];
  components = base: {
    linkers.llvm22-native-alignment = base.linkers.llvm22 // {
      patches = builtins.filter (p: p != "patches/llvm-22-stub-alignment.patch")
        base.linkers.llvm22.patches;
      linkFlags = base.linkers.llvm22.linkFlags ++ [ "-sectalign" "__TEXT" "__stubs" "2" ];
    };
  };
}
