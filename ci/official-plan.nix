{ selection }:
let
  references = builtins.fromJSON selection;
  catalog = import ./official-references.nix;
  policy = import ./official-policy.nix;
  unique = builtins.attrNames (builtins.listToAttrs (map (id: { name = id; value = true; }) references));
  rows = map (reference:
    let d = catalog.${reference}; in {
      inherit reference;
      inherit (d) adapter runner toolchain intermediates;
      java = if d.java == null then "" else policy.toolchain.${d.java};
    }) references;
in
assert builtins.isList references && references != [];
assert builtins.length unique == builtins.length references;
assert builtins.all (id: builtins.hasAttr id catalog) references;
assert builtins.length references * 2 <= 256;
{
  build.include = builtins.concatMap (row: map (replica: row // { inherit replica; }) [ 1 2 ]) rows;
  compare.include = map (reference: { inherit reference; }) references;
}
