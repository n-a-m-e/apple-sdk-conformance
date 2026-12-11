# Archived independently prepared inputs, diagnostic relinks only.
let
  registry = import ../handmade-c-alternative-linkers.nix;
  lookup = id: builtins.head (builtins.filter (t: t.id == id) registry.tools);
  baseline = [ { id = "cctools-classic"; kind = "cctools-closure"; }
    (lookup "mold-rust") (lookup "mold-macho") ];
  recovery = [ (builtins.head baseline) { id = "cctools-current"; kind = "cctools-closure"; } (lookup "qld") ];
  mold = [ (lookup "mold-macho") ((lookup "mold-macho") // { id = "mold-smalluuid"; smallContentUuid = true; }) ];
  layout = [ ((lookup "mold-macho") // { id = "mold-legacylayout"; smallContentUuid = true; legacyLayout = true; }) ];
  scope = let requested = builtins.getEnv "NON_LLVM_SCOPE"; in if requested == "" then "recovery" else requested;
  tools = if scope == "baseline" then baseline else if scope == "recovery" then recovery
    else if scope == "mold" then mold
    else if scope == "mold-layout" then layout
    else if scope == "all" then baseline ++ builtins.tail recovery ++ builtins.tail mold ++ layout else throw "Unknown non-LLVM scope";
  profiles = [
    { id = "modern"; nativeRun = "48732173241"; nativeCommit = "54a0c760660e15bccfe1b0c7e5eb3e7ac695bc87"; linuxRun = "48732173241"; linuxCommit = "54a0c760660e15bccfe1b0c7e5eb3e7ac695bc87"; archs = [ "arm64" "x86_64" ]; leaf = "minimal"; legacy = false; }
    { id = "macos"; nativeRun = "48735252663"; nativeCommit = "0c987808b59db3a22fdcf439f903c8f1388c9b0f"; linuxRun = "48738236419"; linuxCommit = "7cefbe7d00714fd922be7b881191ad2d4752de4d"; archs = [ "x86_64" ]; leaf = "minimal"; legacy = true; }
    { id = "imported"; nativeRun = "48744049542"; nativeCommit = "2d67983a5eb601a304d6d2f364007ca21f77f124"; linuxRun = "48744049542"; linuxCommit = "2d67983a5eb601a304d6d2f364007ca21f77f124"; archs = [ "x86_64" ]; leaf = "imported"; legacy = true; }
  ];
in {
  inherit tools profiles scope;
  counts = { configurations = builtins.length tools * 16; attempts = builtins.length tools * 32; };
  matrix.include = builtins.concatMap (tool: map (replica: { inherit tool replica; }) [1 2]) tools;
}
