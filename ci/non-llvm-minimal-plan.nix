# Archived independently prepared inputs, diagnostic relinks only.
let
  registry = import ../handmade-c-alternative-linkers.nix;
  lookup = id: builtins.head (builtins.filter (t: t.id == id) registry.tools);
  baseline = [ { id = "cctools-classic"; kind = "cctools-closure"; }
    (lookup "mold-rust") (lookup "mold-macho") ];
  recovery = [ (builtins.head baseline) { id = "cctools-current"; kind = "cctools-closure"; } (lookup "qld") ];
  mold = [ (lookup "mold-macho") ((lookup "mold-macho") // { id = "mold-smalluuid"; smallContentUuid = true; }) ];
  layout = [ ((lookup "mold-macho") // { id = "mold-legacylayout"; smallContentUuid = true; legacyLayout = true; }) ];
  imports = [ ((builtins.head layout) // { id = "mold-legacyimports"; legacyImports = true; }) ];
  helpers = [ ((builtins.head imports) // { id = "mold-legacyhelper"; legacyHelper = true; }) ];
  multi = [ ((builtins.head helpers) // { id = "mold-legacymulti"; multiHelper = true; }) ];
  triple = [ ((builtins.head multi) // { id = "mold-legacytriple"; tripleHelper = true; }) ];
  armLayout = [ ((lookup "mold-macho") // { id = "mold-arm64layout"; smallContentUuid = true; arm64Layout = true; }) ];
  modernLayout = [ ((builtins.head armLayout) // { id = "mold-modernsimlayout"; modernSimLayout = true; }) ];
  armUuid = [ ((builtins.head armLayout) // { id = "mold-arm64uuid"; largeContentUuid = true; }) ];
  modernUuid = [ ((builtins.head modernLayout) // { id = "mold-modernuuid"; largeContentUuid = true; }) ];
  signedUuid = [ ((builtins.head modernUuid) // { id = "mold-signeduuid"; signedContentUuid = true; }) ];
  kindUuid = [ ((builtins.head signedUuid) // { id = "mold-kinduuid"; kindContentUuid = true; }) ];
  debugUuid = [ ((builtins.head kindUuid) // { id = "mold-debuguuid"; debugContentUuid = true; }) ];
  completeUuid = [ ((builtins.head debugUuid) // { id = "mold-completeuuid"; completeContentUuid = true; }) ];
  arm64 = [ ((lookup "mold-macho") // { id = "mold-smalluuid"; smallContentUuid = true; }) (lookup "qld") (lookup "zig-native") ];
  scope = let requested = builtins.getEnv "NON_LLVM_SCOPE"; in if requested == "" then "recovery" else requested;
  tools = if scope == "baseline" then baseline else if scope == "recovery" then recovery
    else if scope == "mold" then mold
    else if builtins.elem scope [ "mold-layout" "mold-holdout" ] then layout
    else if scope == "arm64" then arm64
    else if scope == "arm64-rsasm-uuid" then armUuid
    else if scope == "modern-rsasm-uuid" then modernUuid
    else if scope == "modern-rsasm-signed-uuid" then signedUuid
    else if scope == "modern-rsasm-kind-uuid" then kindUuid
    else if scope == "modern-rsasm-debug-uuid" then debugUuid
    else if scope == "modern-rsasm-complete-uuid" then completeUuid
    else if scope == "modern-rsasm-layout" then modernLayout
    else if builtins.elem scope [ "arm64-layout" "arm64-cproc" "arm64-cproc12" "arm64-qbego" "arm64-rsasm" "modern-rsasm" ] then armLayout
    else if scope == "mold-imports" then imports
    else if scope == "mold-helper" then helpers
    else if scope == "mold-multi" then multi
    else if scope == "nasm" then helpers
    else if builtins.elem scope [ "nasm-multi" "cproc" "cproc-simple" "cproc-qbe13" "cproc-rsasm" "cproc-rsasm12" ] then multi
    else if scope == "nasm-three" then triple
    else if scope == "zig-arm64" then [ (lookup "zig-native") ]
    else if scope == "all" then baseline ++ builtins.tail recovery ++ builtins.tail mold ++ layout else throw "Unknown non-LLVM scope";
  standardProfiles = [
    { id = "modern"; nativeRun = "48732173241"; nativeCommit = "54a0c760660e15bccfe1b0c7e5eb3e7ac695bc87"; linuxRun = "48732173241"; linuxCommit = "54a0c760660e15bccfe1b0c7e5eb3e7ac695bc87"; archs = [ "arm64" "x86_64" ]; leaf = "minimal"; legacy = false; }
    { id = "macos"; nativeRun = "48735252663"; nativeCommit = "0c987808b59db3a22fdcf439f903c8f1388c9b0f"; linuxRun = "48738236419"; linuxCommit = "7cefbe7d00714fd922be7b881191ad2d4752de4d"; archs = [ "x86_64" ]; leaf = "minimal"; legacy = true; }
    { id = "imported"; nativeRun = "48744049542"; nativeCommit = "2d67983a5eb601a304d6d2f364007ca21f77f124"; linuxRun = "48744049542"; linuxCommit = "2d67983a5eb601a304d6d2f364007ca21f77f124"; archs = [ "x86_64" ]; leaf = "imported"; legacy = true; }
  ];
  armProfiles = [
    { id = "arm64-legacy"; nativeRun = "48734262323"; nativeCommit = "e5af9bbde59ff12bb054fc52cfd4fbac4a911600"; linuxRun = "48735570559"; linuxCommit = "4b8360eb0e56daa2d2c55c06712c8abf7a1058d5"; archs = [ "arm64" ]; leaf = "minimal"; legacy = true; platform = "ios"; minimum = "11.0"; sdkKey = "retargeted"; }
    { id = "arm64-small"; nativeRun = "48737359431"; nativeCommit = "339d6644f63b3dd59672419231a218ec8fa771fb"; linuxRun = "48741367259"; linuxCommit = "12c8fe294e4e7e3e0895f6c75f20019b4ddf2ea8"; archs = [ "arm64" ]; leaf = "minimal"; legacy = true; platform = "ios"; minimum = "11.0"; sdkKey = "retargeted"; noEncryption = true; }
  ];
  holdoutProfiles = [
    { id = "macos-holdout"; nativeRun = "48743410447"; nativeCommit = "4d9eea494dbc86ee67c6d86f28e5f3a41f7e1bea"; linuxRun = "48743410447"; linuxCommit = "4d9eea494dbc86ee67c6d86f28e5f3a41f7e1bea"; archs = [ "x86_64" ]; leaf = "holdout"; legacy = true; }
  ];
  multiProfiles = [
    { id = "macos-multi"; nativeRun = "48754160012"; nativeCommit = "8b40601037c2fac6a5d6cda99500117a5a463a18"; nativeArtifactPrefix = "native-multi"; nativeObjectInput = true; linuxRun = "48744049542"; linuxCommit = "2d67983a5eb601a304d6d2f364007ca21f77f124"; archs = [ "x86_64" ]; leaf = "multi"; legacy = true; }
  ];
  tripleProfiles = map (p: p // { id = "macos-triple"; nativeRun = "48756834548"; nativeCommit = "2ac486e3fb33f67f4d4cdd86a5fc400e10ea139f"; }) multiProfiles;
  nasmProfiles = map (p: p // { sources = [ "asm" ]; freshNasm = true; }) ((builtins.filter (p: p.legacy) standardProfiles) ++ holdoutProfiles);
  nasmMultiProfiles = nasmProfiles ++ map (p: (builtins.removeAttrs p [ "nativeObjectInput" ]) // { sources = [ "asm" ]; freshNasm = true; }) multiProfiles;
  profiles = if builtins.elem scope [ "arm64" "zig-arm64" "arm64-layout" ] then armProfiles else if scope == "mold-holdout" then holdoutProfiles
    else if builtins.elem scope [ "modern-rsasm" "modern-rsasm-layout" "modern-rsasm-uuid" "modern-rsasm-signed-uuid" "modern-rsasm-kind-uuid" "modern-rsasm-debug-uuid" "modern-rsasm-complete-uuid" ] then map (p: p // { sources = [ "asm" ]; freshRsasm = true; }) (builtins.filter (p: p.id == "modern") standardProfiles)
    else if builtins.elem scope [ "arm64-rsasm" "arm64-rsasm-uuid" ] then map (p: p // { sources = [ "asm" ]; freshRsasm = true; }) armProfiles
    else if builtins.elem scope [ "arm64-cproc" "arm64-cproc12" "arm64-qbego" ] then map (p: p // { sources = [ "c" ]; freshCproc = true; cprocSource = if scope == "arm64-cproc12" then "github:michaelforney/cproc/6e8426cba04bb95952355e3967b749b47037c7c2" else "github:michaelforney/cproc/d1c53ddf56571573a7025324c8dd5c6d547a4d1f"; qbeRelease = if scope == "arm64-cproc12" then "1.2" else "1.3"; qbeGo = scope == "arm64-qbego"; assembler = "rsasm"; cSource = "minimal.c"; }) armProfiles
    else if scope == "nasm" then nasmProfiles
    else if scope == "nasm-multi" then nasmMultiProfiles
    else if scope == "nasm-three" then nasmMultiProfiles ++ map (p: (builtins.removeAttrs p [ "nativeObjectInput" ]) // { sources = [ "asm" ]; freshNasm = true; }) tripleProfiles
    else if builtins.elem scope [ "cproc" "cproc-simple" "cproc-qbe13" "cproc-rsasm" "cproc-rsasm12" ] then map (p: (builtins.removeAttrs p [ "nativeObjectInput" ]) // { sources = [ "c" ]; freshCproc = true; cprocSource = if builtins.elem scope [ "cproc-qbe13" "cproc-rsasm" ] then "github:michaelforney/cproc/d1c53ddf56571573a7025324c8dd5c6d547a4d1f" else "github:michaelforney/cproc/6e8426cba04bb95952355e3967b749b47037c7c2"; qbeRelease = if builtins.elem scope [ "cproc-qbe13" "cproc-rsasm" ] then "1.3" else "1.2"; assembler = if builtins.elem scope [ "cproc-rsasm" "cproc-rsasm12" ] then "rsasm" else "yasm"; cSource = if p.id == "macos-multi" then "multi.c" else "minimal.c"; }) (if scope == "cproc" then multiProfiles else (builtins.filter (p: p.legacy) standardProfiles) ++ holdoutProfiles)
    else if scope == "mold-multi" then (builtins.filter (p: p.legacy) standardProfiles) ++ holdoutProfiles ++ multiProfiles
    else if builtins.elem scope [ "mold-imports" "mold-helper" ] then (builtins.filter (p: p.legacy) standardProfiles) ++ holdoutProfiles
    else standardProfiles;
  perTool = builtins.foldl' (n: p: n + 2 * builtins.length p.archs * builtins.length (p.sources or [ "asm" "c" ])) 0 profiles;
in {
  inherit tools profiles scope;
  counts = { configurations = builtins.length tools * perTool; attempts = builtins.length tools * perTool * 2; };
  matrix.include = builtins.concatMap (tool: map (replica: { inherit tool replica; }) [1 2]) tools;
}
