# Build metadata is separate from immutable source identities.
# Each reference chooses an existing upstream adapter and host requirements.
let
  defaults = { runner = "macos-26"; toolchain = "standard"; java = null; intermediates = false; };
  catalog = {
    padmint = { adapter = "padmint"; };
    kmp-app-template = { adapter = "compose"; java = "zuluKmp"; };
    people-in-space = { adapter = "people"; java = "zuluPeople"; intermediates = true; };
    day-showcase = { adapter = "day"; runner = "xcode-27"; toolchain = "day"; };
    isim = { adapter = "native"; };
    omarchy-apple-dev = { adapter = "native"; };
  };
  sources = builtins.fromJSON (builtins.readFile ./official-sources.json);
in
assert builtins.attrNames catalog == builtins.attrNames sources;
builtins.mapAttrs (_: value: defaults // value) catalog
