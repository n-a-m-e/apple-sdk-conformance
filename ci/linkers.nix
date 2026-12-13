let
  sources = import ./sources.nix;
  releases = sources.llvmReleases;
  versions = builtins.attrNames releases;
  # One ordered patch series for every registered LLVM version.
  llvmPatches = map (name: "patches/llvm-" + name + ".patch")
    [ "compact-unwind"
      "18-dylib-timestamp" "18-load-commands" "18-page-linkedit"
      "22-header-reservation" "22-stub-alignment"
      "18-symbol-strings" "18-indirect-symbols" "18-bind-only-offset"
      "chained-empty-string"
      "18-export-trie" "18-stub-binder" ];
  moldPatches = map (n: "patches/mold-" + n + ".patch")
    [ "content-uuid" "arm64-small-layout" "modern-simulator-layout" "modern-stub-alignment" "modern-single-unwind" ];
  upstream = v: {
    kind = "lld"; version = v; release = releases.${v}; hosts = [ "linux" ]; baseline = "apple-modern";
    nixpkgs = sources.llvmNixpkgs v;
    package = "llvmPackages_" + v + ".lld";
    executable = "ld64.lld"; linkFlags = [ "-fixup_chains" ];
    patches = [];
  };
  llvmVariants = {
    "" = { patches = llvmPatches; };
    "-upstream" = {};
    "-pristine" = { packagingPatches = false; };
  };
  mold = { kind = "mold"; sourceKey = "mold"; hosts = [ "linux" ]; baseline = "apple-modern";
    executable = "ld64.mold"; linkFlags = [ "-fixup_chains" ]; patches = []; };
  moldWithoutStubAlignment = mold // {
    patches = builtins.filter (p: p != "patches/mold-modern-stub-alignment.patch") moldPatches;
  };
  independent = sourceKey: executable: {
    kind = "external"; inherit sourceKey executable;
    hosts = [ "linux" ]; baseline = "apple-modern"; linkFlags = [];
  };
  classic = sourceKey: {
    kind = "cctools"; inherit sourceKey; hosts = [ "linux" ]; baseline = "apple-classic";
    executable = "aarch64-apple-darwin14-ld"; linkFlags = [];
  };
  nativeStubAlignment = [ "-sectalign" "__TEXT" "__stubs" "2" ];
  llvmLinkers = builtins.listToAttrs (builtins.concatMap (version:
    map (suffix: {
      name = "llvm" + version + suffix;
      value = upstream version // llvmVariants.${suffix};
    }) (builtins.attrNames llvmVariants)) versions);
in {
  apple-modern = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-modern";
    executable = "ld"; linkFlags = [ "-Wl,-ld_new" ]; };
  apple-classic = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-classic";
    executable = "ld"; linkFlags = [ "-Wl,-ld_classic" ]; };
  mold = mold // { patches = moldPatches; };
  mold-upstream = mold;
  mold-main-upstream = mold // { sourceKey = "mold-main"; };
  mold-no-stub-alignment = moldWithoutStubAlignment;
  mold-native-stub-alignment = moldWithoutStubAlignment // { linkFlags = mold.linkFlags ++ nativeStubAlignment; };
  mold-main-native-stub-alignment = mold // { sourceKey = "mold-main"; linkFlags = mold.linkFlags ++ nativeStubAlignment; };
  bald = independent "bald" "bald-macho";
  wild = independent "wild" "wild";
  mold-cpp-historical = independent "mold-cpp-historical" "ld64.mold";
  zld-rexicon = independent "zld-rexicon" "ld64.zld";
  zld-luuk = independent "zld-luuk" "ld64.zld";
  zelda = independent "zelda" "ld64.zld";
  zld-moosichu = independent "zld-moosichu" "ld64.zld";
  zig-native = {
    kind = "external"; hosts = [ "linux" ]; baseline = "apple-modern";
    nixpkgs = "nixpkgs"; package = sources.zigReleases."17".package;
    release = sources.zigReleases."17".release;
    executable = "zig"; linkFlags = [];
    linkCommand = [ "{linker}" "build-exe" "-fno-lld" "-target" "aarch64-ios.{deployment}"
      "--sysroot" "{sdk}" "-L" "{sdk}/usr/lib" "{object}" "-lSystem"
      "-fno-adhoc-codesign" "{libraries}" "-femit-bin={output}" ];
  };
  # The upstream Mach-O backend only supports static output. Request the
  # original dynamic application anyway, without an alternate static link.
  xold = independent "xold" "xold" // {
    linkCommand = [ "{linker}" "--dynamic-exec" "--sysroot" "{sdk}" "-L" "{sdk}/usr/lib"
      "{object}" "-l" "System" "{libraries}" "-o" "{output}" ];
  };
  qld = independent "qld" "qld";
  sold = independent "sold" "ld64.sold";
  forged = independent "forged" "ld64.sold";
  cctools = classic "cctools";
  cctools-current = classic "cctools-current";
} // llvmLinkers
