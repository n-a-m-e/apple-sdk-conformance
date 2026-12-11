# Pinned upstream Git source only; no vendored trees.
uri:
let pin = builtins.match "github:([^/]+)/([^/]+)/([0-9a-f]{40})" uri;
in
assert pin != null;
builtins.fetchTree {
  type = "github";
  owner = builtins.elemAt pin 0;
  repo = builtins.elemAt pin 1;
  rev = builtins.elemAt pin 2;
}
