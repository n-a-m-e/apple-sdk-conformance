# The suite declares test selections; source identity comes only from source-lock.json.
let
  catalog = builtins.fromJSON (builtins.readFile ../tests/upstream-macho/suite.json);
  lock = (import ./sources.nix).lock;
  pin = version: name: {
    commit = lock.git.${name}.rev;
    release = "llvmorg-" + lock.llvm.${version}.version;
  };
in
catalog // pin catalog.commonVersion "lit" // {
  matching = builtins.listToAttrs (map (version: {
    name = version;
    value = pin version ("lit" + version);
  }) catalog.matchingVersions);
}
