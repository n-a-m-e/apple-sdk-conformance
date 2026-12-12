let
  versions = builtins.attrNames (import ./sources.nix).llvmReleases;
  patchedVersions = builtins.filter (v: v != "17") versions;
  # Native ordered patch lists. Version differences are explicit, not feature
  # dependencies resolved at evaluation time.
  llvmPatches = v: map (name: "patches/llvm-" + name + ".patch") (
    [ "18-runtime-includes" (if builtins.elem v [ "18" "19" "20" ] then "18-compact-unwind" else "22-compact-unwind")
      "18-dylib-timestamp" "18-load-commands" "18-page-linkedit" ]
    ++ (if v == "22" then [ "22-header-reservation" "22-stub-alignment" ] else [])
    ++ [ "18-symbol-strings" "18-indirect-symbols" "18-bind-only-offset"
      (if v == "18" then "18-chained-empty-string" else "22-chained-empty-string")
      "18-export-trie" "18-stub-binder" ]);
  llvmRuntime = {
    CG_COMPACT_LAST_UNWIND = "8";
    CG_PAGE_LINKEDIT = "1";
    CG_STUBS_FIRST = "1";
    CG_MODERN_COMMAND_ORDER = "1";
    CG_SOURCE_VERSION = "1";
    CG_LOCAL_SINGLETON_ENCODINGS = "1";
    CG_ALIGN_UNWIND_PAGE = "1";
    CG_SORT_SYMBOL_STRINGS = "1";
    CG_CHAINED_EMPTY_STRING = "1";
    CG_POSTORDER_TRIE = "1";
    CG_BIND_ONLY_OFFSET_POINTERS = "1";
    CG_MODERN_DYLIB_TIMESTAMP = "1";
  };
  moldPatches = map (n: "patches/mold-" + n + ".patch")
    [ "content-uuid" "arm64-small-layout" "modern-simulator-layout" "modern-stub-alignment" "modern-single-unwind" ];
  llvm = v: {
    kind = "lld"; version = v; hosts = [ "linux" ]; baseline = "apple-modern";
    scope = if v == "22" then "full" else "experimental"; identity = "genuine";
    requiredSdkCapabilities = if v == "22" then [] else [ "llvm-version-sweep" ];
    patches = llvmPatches v; runtime = llvmRuntime;
  };
  upstream = v: (llvm v) // {
    patches = []; runtime = {}; focusedOnly = true; requiredSdkCapabilities = [];
  };
  pristine = v: (upstream v) // { buildOptions.packagingPatches = false; };
  named = vs: prefix: fn: builtins.listToAttrs (map (v: { name = "llvm" + v + prefix; value = fn v; }) vs);
in {
  apple-modern = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-modern"; scope = "smoke"; identity = "genuine"; };
  apple-classic = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-classic"; scope = "full"; identity = "genuine"; };
  mold = { patches = moldPatches; kind = "mold"; profile = "handmade"; hosts = [ "linux" ]; baseline = "apple-modern"; scope = "smoke"; identity = "genuine"; };
  mold-compat = { patches = moldPatches ++ [ "patches/mold-synthetic-metadata.patch" ]; kind = "mold"; profile = "synthetic"; hosts = [ "linux" ]; baseline = "apple-modern"; scope = "smoke"; identity = "synthetic"; focusedOnly = true; };
  mold-upstream = { kind = "mold"; profile = "upstream"; hosts = [ "linux" ]; baseline = "apple-modern"; scope = "experimental"; identity = "genuine"; patches = []; runtime = {}; focusedOnly = true; };
  cctools = { kind = "cctools"; hosts = [ "linux" ]; baseline = "apple-classic"; scope = "full"; identity = "genuine"; };
} // named patchedVersions "" llvm // named patchedVersions "-upstream" upstream // named versions "-pristine" pristine
  // { llvm17 = (upstream "17") // { focusedOnly = false; }; }
