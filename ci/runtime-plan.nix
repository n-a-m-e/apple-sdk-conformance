{ mode }:
let
  suite = builtins.fromJSON (builtins.readFile ../tests/mold-macho.json);
  selected = suite.modes.${mode};
in
assert builtins.length suite.profiles * 2 <= 256;
{
  include = builtins.concatMap (linker: map (replica: {
    inherit linker replica mode;
    inherit (suite) runner;
    inherit (selected) rosetta;
  }) [ 1 2 ]) suite.profiles;
}
