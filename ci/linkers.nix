let
  both = [ "linux" "macos" ];
  versions = builtins.attrNames (import ./sources.nix).llvmReleases;
  llvm = v: {
    kind = "lld"; version = v; hosts = [ "linux" ]; baseline = "apple-modern";
    scope = if v == "22" then "full" else "experimental"; identity = "genuine";
    requiredSdkCapabilities = if v == "22" then [] else [ "llvm-version-sweep" ];
  };
  upstream = v: (llvm v) // {
    compatibility = []; runtime = {}; focusedOnly = true; requiredSdkCapabilities = [];
  };
  pristine = v: (upstream v) // { buildOptions.packagingPatches = false; };
  named = prefix: fn: builtins.listToAttrs (map (v: { name = "llvm" + v + prefix; value = fn v; }) versions);
in {
  apple-modern = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-modern"; scope = "smoke"; identity = "genuine"; };
  apple-classic = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-classic"; scope = "full"; identity = "genuine"; };
  mold = { kind = "mold"; profile = "handmade"; hosts = both; baseline = "mold"; scope = "smoke"; identity = "genuine"; };
  mold-compat = { kind = "mold"; profile = "synthetic"; hosts = [ "linux" ]; baseline = "apple-modern"; scope = "smoke"; identity = "synthetic"; alignmentScope = "smoke"; };
  mold-upstream = { kind = "mold"; profile = "upstream"; hosts = [ "linux" ]; baseline = "apple-modern"; scope = "experimental"; identity = "genuine"; compatibility = []; runtime = {}; focusedOnly = true; };
  cctools = { kind = "cctools"; hosts = [ "linux" ]; baseline = "apple-classic"; scope = "full"; identity = "genuine"; };
} // named "" llvm // named "-upstream" upstream // named "-pristine" pristine
