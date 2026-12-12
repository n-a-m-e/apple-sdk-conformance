# Verify the native NAR lock against the revisions declared in flake.nix.
# Before deliberate lock generation, report the missing lock without inventing it.
let
  sources = import ./sources.nix;
  expected = builtins.attrNames sources.flakeInputs;
  present = builtins.pathExists ../flake.lock;
  lock = if present then builtins.fromJSON (builtins.readFile ../flake.lock) else null;
  root = if present then lock.nodes.${lock.root}.inputs else {};
  valid = name:
    let node = lock.nodes.${root.${name}}.locked;
        pin = sources.lock.git.${name};
    in node.type == "github" && node.rev == pin.rev
      && node.owner + "/" + node.repo == pin.repo
      && (node.dir or "") == (pin.dir or "")
      && builtins.match "sha256-[A-Za-z0-9+/]{43}=" node.narHash != null
      && (!(pin ? narHash) || node.narHash == pin.narHash);
in
assert !present || (builtins.attrNames root == expected
  && builtins.all valid expected);
{ narLockPresent = present; narLockedInputs = if present then builtins.length expected else 0; }
