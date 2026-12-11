# Diagnostic-only variations; inherit existing version pins and closest layout family.
let
  versions = import ./llvm-versions.nix {};
  tools = map (version: {
    kind = "patched-lld";
    inherit version;
    appleMetadataDiagnostic = true;
    skipOpportunisticBinder = version != "17";
    alignX86Stubs = version == "22";
    modernHeaderReservation = version == "22";
  }) versions;
  entries = map (tool: { inherit tool; inherit (tool) version; inherit (import ./patched-llvm.nix { inherit tool; }) key; }) tools;
in {
  packages.include = entries;
  relinks.include = builtins.concatLists (map (entry: map (replica: entry // { inherit replica; }) [ 1 2 ]) entries);
}