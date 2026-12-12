# The suite declares test selections; on-demand revisions come from the source manifest.
let
  catalog = builtins.fromJSON (builtins.readFile ../tests/upstream-macho/suite.json);
  sources = import ./sources.nix;
  inherit (sources) lock;
  pin = version: name: {
    sourceKey = name;
    commit = lock.git.${name}.rev;
    uri = sources.uri name;
    release = "llvmorg-" + lock.llvm.${version}.version;
  };
in
catalog // pin catalog.commonVersion "lit" // {
  matching = builtins.listToAttrs (map (version: {
    name = version;
    value = pin version ("lit" + version);
  }) catalog.matchingVersions);
}
