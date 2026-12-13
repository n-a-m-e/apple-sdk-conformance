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
assert builtins.elem catalog.commonVersion versions;
assert builtins.all (v: builtins.elem v versions) (catalog.compilerSiteVersions ++ catalog.matchingAdditionalVersions);
catalog // {
  inherit versions;
  matching = builtins.listToAttrs (map (version: {
    name = version;
    value = pin version;
  }) versions);
}
