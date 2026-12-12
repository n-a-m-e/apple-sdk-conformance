# Build metadata is separate from immutable source identities.
# Each reference chooses an existing upstream adapter and host requirements.
let
  defaults = { runner = "macos-26"; toolchain = "standard"; java = null; products = [ "executable" "payload.tar" ]; };
  catalog = {
    padmint = { adapter = "padmint"; products = defaults.products ++ [ "PadMint-ios-unsigned.ipa" ]; };
    kmp-app-template = { adapter = "compose"; java = "zuluKmp"; };
    people-in-space = { adapter = "people"; java = "zuluPeople"; };
    day-showcase = { adapter = "day"; runner = "xcode-27"; toolchain = "day"; products = defaults.products ++ [ "Day-Showcase-ios-unsigned.ipa" ]; };
    omarchy-apple-dev = { adapter = "native"; };
  };
  sources = (import ./sources.nix).official;
in
assert builtins.all (name: builtins.hasAttr name sources) (builtins.attrNames catalog);
builtins.mapAttrs (name: value: let d = defaults // value; in d // { source = sources.${name}; java = if d.java == null then "" else (import ./official-policy.nix).toolchain.${d.java}; }) catalog
