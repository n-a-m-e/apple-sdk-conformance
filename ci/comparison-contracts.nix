# Portable comparison data, evaluated and validated by Nix; runtime readers
# consume exactly the same JSON without requiring Nix on lightweight runners.
let
  registry = builtins.fromJSON (builtins.readFile ./comparison-contracts.json);
  unique = xs: builtins.length xs == builtins.length (builtins.attrNames (builtins.listToAttrs (map (name: { inherit name; value = true; }) xs)));
  validPath = p: builtins.match "[a-zA-Z0-9_.@/-]+" p != null && builtins.substring 0 1 p != "/" && builtins.match "(^|.*/)\\.\\.(/.*|$)" p == null;
in
assert registry.schemaVersion == 1;
assert builtins.all (c: let files = c.required ++ c.optional; in files != [] && unique files && builtins.all validPath files) (builtins.attrValues registry.contracts);
registry
