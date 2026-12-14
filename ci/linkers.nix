let
  sources = import ./sources.nix;
  releases = sources.llvmReleases;
  versions = builtins.attrNames releases;
  # Commands are part of each tool's native interface, not inferred from
  # a classification label or the selected execution host.
  direct = [
    "{linker}" "-arch" "{arch}" "-platform_version" "{platform}"
    "{deployment}" "{sdkVersion}" "-no_adhoc_codesign" "{linkFlags}"
    "-syslibroot" "{sdk}" "{object}" "-lSystem" "{libraries}" "-o" "{output}"
  ];
  apple = [
    "{compiler}" "-target" "{triple}" "-isysroot" "{sdk}" "{linkFlags}"
    "-Wl,-no_adhoc_codesign" "{object}" "{libraries}" "-o" "{output}"
  ];
  # The installed ld dispatches the same selector passed by Clang's -Wl.
  # A version probe must not describe only the default linker when the
  # measured command explicitly selects the other native implementation.
  appleLinker = selector: {
    linkCommand = apple; clangLinkInterface = "driver"; hosts = [ "macos" ];
    executable = "ld"; versionArgs = [ selector "-v" ]; linkFlags = [ ("-Wl," + selector) ];
  };
  # One ordered patch series for every registered LLVM version.
  llvmPatches = map (name: "patches/llvm-" + name + ".patch")
    [ "compact-unwind"
      "dylib-timestamp" "load-commands" "page-linkedit"
      "header-reservation" "stub-alignment"
      "symbol-strings" "indirect-symbols" "bind-only-offset"
      "chained-empty-string"
      "export-trie" "stub-binder" ];
  moldPatches = map (n: "patches/mold-" + n + ".patch")
    [ "content-uuid" "arm64-small-layout" "modern-simulator-layout" "modern-stub-alignment" "modern-single-unwind" ];
  upstream = v: sources.llvmPackage v "lld" // {
    linkCommand = direct; clangLinkInterface = "darwin"; hosts = [ "linux" "macos" ];
    executable = "ld64.lld"; linkFlags = [ "-fixup_chains" ];
  };
  llvmVariants = {
    "" = { patches = llvmPatches; };
    "-upstream" = {};
    "-pristine" = { packagingPatches = false; };
  };
  independent = sourceKey: executable: {
    linkCommand = direct; clangLinkInterface = "darwin"; inherit sourceKey executable;
    hosts = [ "linux" ]; linkFlags = [];
  };
  mold = independent "mold" "mold" // { linkFlags = [ "-fixup_chains" ]; };
  classic = sourceKey: independent sourceKey "aarch64-apple-darwin14-ld" // {
    baseline = "apple-classic";
  };
  llvmLinkers = builtins.listToAttrs (builtins.concatMap (version:
    map (suffix: {
      name = "llvm" + version + suffix;
      value = upstream version // llvmVariants.${suffix};
    }) (builtins.attrNames llvmVariants)) versions);
in {
  apple-modern = appleLinker "-ld_new";
  apple-classic = appleLinker "-ld_classic" // { baseline = "apple-classic"; };
  mold = mold // { patches = moldPatches; };
  # Historical exact-match control; emitted tool identity is not provenance.
  mold-apple-metadata-compat = mold // {
    patches = moldPatches ++ [ "patches/mold-apple-metadata-compat.patch" ];
    emulatedToolIdentity = { tool = 3; version = 80609536; };
  };
  mold-upstream = mold;
  mold-main-upstream = mold // { sourceKey = "mold-main"; executable = "ld64.mold"; };
  bald = independent "bald" "bald-macho";
  wild = independent "wild" "wild";
  mold-cpp-historical = independent "mold-cpp-historical" "ld64.mold";
  zld-rexicon = independent "zld-rexicon" "ld64.zld";
  zld-luuk = independent "zld-luuk" "ld64.zld";
  zelda = independent "zelda" "ld64.zld";
  zld-moosichu = independent "zld-moosichu" "ld64.zld";
  # The upstream Mach-O backend only supports static output. Request the
  # original dynamic application anyway, without an alternate static link.
  xold = builtins.removeAttrs (independent "xold" "xold") [ "clangLinkInterface" ] // {
    linkCommand = [ "{linker}" "--dynamic-exec" "--sysroot" "{sdk}" "-L" "{sdk}/usr/lib"
      "{object}" "-l" "System" "{libraries}" "-o" "{output}" ];
  };
  qld = independent "qld" "qld";
  sold = independent "sold" "ld64.sold";
  forged = independent "forged" "ld64.sold";
  cctools = classic "cctools";
  cctools-current = classic "cctools-current";
} // llvmLinkers // builtins.listToAttrs (map (version: {
  name = "zig" + version + "-native";
  value = {
    hosts = [ "linux" ];
    inherit (sources.zigReleases.${version}) nixpkgs package release;
    executable = "zig"; versionArgs = [ "version" ]; linkFlags = [];
    linkCommand = [ "{linker}" "build-exe" "-fno-lld" "-target" "{processor}-ios.{deployment}{abiSuffix}"
      "--sysroot" "{sdk}" "-L" "{sdk}/usr/lib" "{object}" "-lSystem"
      "-fno-adhoc-codesign" "{libraries}" "-femit-bin={output}" ];
  };
}) (builtins.attrNames sources.zigReleases))
