# Verify the native NAR lock against the revisions declared in flake.nix.
# A committed lock is mandatory for every resolved experiment.
let
  sources = import ./sources.nix;
  expected = builtins.attrNames sources.flakeInputs;
  lock = builtins.fromJSON (builtins.readFile ../flake.lock);
  root = lock.nodes.${lock.root}.inputs;
  valid = name:
    let node = lock.nodes.${root.${name}}.locked;
        pin = sources.lock.git.${name};
    in builtins.all (key: (node.${key} or null) == pin.${key}) (builtins.attrNames pin)
      && builtins.match "sha256-[A-Za-z0-9+/]{43}=" node.narHash != null;
in
assert builtins.attrNames root == expected;
assert builtins.all valid expected;
{ narLockedInputs = builtins.length expected; }
