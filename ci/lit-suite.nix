# Test selections use the existing native flake source pins.
let
  catalog = builtins.fromJSON (builtins.readFile ../tests/upstream-macho/suite.json);
  sources = import ./sources.nix;
  inherit (sources) lock;
  versions = builtins.filter (version: builtins.hasAttr ("lit" + version) sources.flakeInputs)
    (builtins.attrNames sources.llvmReleases);
  pin = version: let name = "lit" + version; in {
    inspectVersion = version;
    sourceKey = name;
    commit = lock.git.${name}.rev;
    uri = sources.uri name;
    release = "llvmorg-" + lock.llvm.${version}.version;
  };
in
assert versions != [];
catalog // {
  inherit versions;
  # Hold one actual upstream test source fixed across linker variants.
  # A tool release without a pinned test source cannot become this default.
  commonVersion = sources.newest (v: sources.llvmReleases.${v}) versions;
  matching = builtins.listToAttrs (map (version: {
    name = version;
    value = pin version;
  }) versions);
}
