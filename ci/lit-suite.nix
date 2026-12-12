# Test selections use the existing native flake source pins.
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
    value = pin version (if version == catalog.commonVersion then "lit" else "lit" + version);
  }) catalog.matchingVersions);
}
