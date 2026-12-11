let both = [ "linux" "macos" ]; in {
  apple-modern = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-modern"; scope = "smoke"; identity = "genuine"; };
  apple-classic = { kind = "native"; hosts = [ "macos" ]; baseline = "apple-classic"; scope = "full"; identity = "genuine"; };
  mold = { kind = "mold"; profile = "handmade"; hosts = both; baseline = "mold"; scope = "smoke"; identity = "genuine"; };
  mold-compat = { kind = "mold"; profile = "synthetic"; hosts = [ "linux" ]; baseline = "apple-modern"; scope = "smoke"; identity = "synthetic"; alignmentScope = "smoke"; };
  cctools = { kind = "cctools"; hosts = [ "linux" ]; baseline = "apple-classic"; scope = "full"; identity = "genuine"; };
} // builtins.listToAttrs (map (v: { name = "llvm" + toString v; value = { kind = "lld"; version = toString v; hosts = [ "linux" ]; baseline = "apple-modern"; scope = if v == 22 then "full" else "experimental"; identity = "genuine"; requiredSdkCapabilities = if v == 22 then [] else [ "llvm-version-sweep" ]; }; }) [ 18 19 20 21 22 23 ])
