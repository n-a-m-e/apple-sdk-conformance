# Patch names, ordering, and runtime options are data, not build scripts.
let
  groups = {
    "18" = {
      runtime-includes = "patches/llvm-18-runtime-includes.patch";
      compact-unwind = "patches/llvm-18-compact-unwind.patch";
      dylib-timestamp = "patches/llvm-18-dylib-timestamp.patch";
      load-commands = "patches/llvm-18-load-commands.patch";
      page-linkedit = "patches/llvm-18-page-linkedit.patch";
      symbol-strings = "patches/llvm-18-symbol-strings.patch";
      indirect-symbols = "patches/llvm-18-indirect-symbols.patch";
      bind-only-offset = "patches/llvm-18-bind-only-offset.patch";
      chained-empty-string = "patches/llvm-18-chained-empty-string.patch";
      export-trie = "patches/llvm-18-export-trie.patch";
      stub-binder = "patches/llvm-18-stub-binder.patch";
    };
    "22" = {
      runtime-includes = "patches/llvm-18-runtime-includes.patch";
      compact-unwind = "patches/llvm-22-compact-unwind.patch";
      dylib-timestamp = "patches/llvm-18-dylib-timestamp.patch";
      load-commands = "patches/llvm-18-load-commands.patch";
      page-linkedit = "patches/llvm-18-page-linkedit.patch";
      header-reservation = "patches/llvm-22-header-reservation.patch";
      stub-alignment = "patches/llvm-22-stub-alignment.patch";
      symbol-strings = "patches/llvm-18-symbol-strings.patch";
      indirect-symbols = "patches/llvm-18-indirect-symbols.patch";
      bind-only-offset = "patches/llvm-18-bind-only-offset.patch";
      chained-empty-string = "patches/llvm-22-chained-empty-string.patch";
      export-trie = "patches/llvm-18-export-trie.patch";
      stub-binder = "patches/llvm-18-stub-binder.patch";
    };
    "19-20" = {
      runtime-includes = "patches/llvm-18-runtime-includes.patch";
      compact-unwind = "patches/llvm-18-compact-unwind.patch";
      dylib-timestamp = "patches/llvm-18-dylib-timestamp.patch";
      load-commands = "patches/llvm-18-load-commands.patch";
      page-linkedit = "patches/llvm-18-page-linkedit.patch";
      symbol-strings = "patches/llvm-18-symbol-strings.patch";
      indirect-symbols = "patches/llvm-18-indirect-symbols.patch";
      bind-only-offset = "patches/llvm-18-bind-only-offset.patch";
      chained-empty-string = "patches/llvm-22-chained-empty-string.patch";
      export-trie = "patches/llvm-18-export-trie.patch";
      stub-binder = "patches/llvm-18-stub-binder.patch";
    };
    "21-23" = {
      runtime-includes = "patches/llvm-18-runtime-includes.patch";
      compact-unwind = "patches/llvm-22-compact-unwind.patch";
      dylib-timestamp = "patches/llvm-18-dylib-timestamp.patch";
      load-commands = "patches/llvm-18-load-commands.patch";
      page-linkedit = "patches/llvm-18-page-linkedit.patch";
      symbol-strings = "patches/llvm-18-symbol-strings.patch";
      indirect-symbols = "patches/llvm-18-indirect-symbols.patch";
      bind-only-offset = "patches/llvm-18-bind-only-offset.patch";
      chained-empty-string = "patches/llvm-22-chained-empty-string.patch";
      export-trie = "patches/llvm-18-export-trie.patch";
      stub-binder = "patches/llvm-18-stub-binder.patch";
    };
  };
  llvmGroup = { "18" = "18"; "19" = "19-20"; "20" = "19-20"; "21" = "21-23"; "22" = "22"; "23" = "21-23"; };
  order = [ "runtime-includes" "compact-unwind" "dylib-timestamp" "load-commands" "page-linkedit" "header-reservation" "stub-alignment" "symbol-strings" "indirect-symbols" "bind-only-offset" "chained-empty-string" "export-trie" "stub-binder" ];
  moldOrder = [ "content-uuid" "arm64-small-layout" "modern-simulator-layout" "modern-stub-alignment" "modern-single-unwind" "synthetic-metadata" ];
  mold = builtins.listToAttrs (map (name: { inherit name; value = "patches/mold-${name}.patch"; }) moldOrder);
  switches = {
    CG_COMPACT_LAST_UNWIND = { feature = "compact-unwind"; values = [ "4" "8" "16" "32" ]; default = "8"; };
    CG_PAGE_LINKEDIT = { feature = "page-linkedit"; values = [ "1" ]; default = "1"; };
    CG_STUBS_FIRST = { feature = "indirect-symbols"; values = [ "1" ]; default = "1"; };
    CG_MODERN_COMMAND_ORDER = { feature = "load-commands"; values = [ "1" ]; default = "1"; };
    CG_SOURCE_VERSION = { feature = "load-commands"; values = [ "1" ]; default = "1"; };
    CG_LOCAL_SINGLETON_ENCODINGS = { feature = "compact-unwind"; values = [ "1" ]; default = "1"; };
    CG_ALIGN_UNWIND_PAGE = { feature = "compact-unwind"; values = [ "1" ]; default = "1"; };
    CG_SORT_SYMBOL_STRINGS = { feature = "symbol-strings"; values = [ "1" ]; default = "1"; };
    CG_CHAINED_EMPTY_STRING = { feature = "chained-empty-string"; values = [ "1" ]; default = "1"; };
    CG_POSTORDER_TRIE = { feature = "export-trie"; values = [ "1" ]; default = "1"; };
    CG_BIND_ONLY_OFFSET_POINTERS = { feature = "bind-only-offset"; values = [ "1" ]; default = "1"; };
    CG_MODERN_DYLIB_TIMESTAMP = { feature = "dylib-timestamp"; values = [ "1" ]; default = "1"; };
  };
  table = definition:
    if definition.kind == "lld" then (if definition.version == "17" then {} else groups.${llvmGroup.${definition.version}})
    else if definition.kind == "mold" then mold else {};
  all = definition: builtins.filter (n: builtins.hasAttr n (table definition))
    (if definition.kind == "mold" then moldOrder else order);
  resolve = definition: requested:
    let
      available = table definition;
      runtimeFeatures = map (s: s.feature) (builtins.attrValues switches);
      needsHeaders = definition.kind == "lld" && builtins.any (n: builtins.elem n runtimeFeatures) requested;
      names = builtins.filter (n: builtins.elem n requested || (n == "runtime-includes" && needsHeaders)) (all definition);
    in
    assert builtins.all (n: builtins.hasAttr n available) requested;
    assert builtins.length requested == builtins.length (builtins.attrNames (builtins.listToAttrs (map (n: { name = n; value = true; }) requested)));
    { inherit names; paths = map (n: available.${n}) names; };
  defaults = definition: if definition.kind == "lld" then all definition
    else if definition.kind == "mold" then builtins.filter (n: n != "synthetic-metadata" || definition.profile == "synthetic") moldOrder
    else [];
  runtime = features: requested:
    let allowed = builtins.filter (n: builtins.elem switches.${n}.feature features) (builtins.attrNames switches);
        values = if requested == null then builtins.listToAttrs (map (n: { name = n; value = switches.${n}.default; }) allowed) else requested;
    in
    assert builtins.all (n: builtins.elem n allowed && builtins.elem values.${n} switches.${n}.values) (builtins.attrNames values);
    values;
in { inherit all resolve defaults runtime switches;
  paths = builtins.attrValues mold ++ builtins.concatMap builtins.attrValues (builtins.attrValues groups);
}
