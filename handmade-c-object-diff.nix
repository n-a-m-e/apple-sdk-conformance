# Compare previously successful, nonmatching object pairs, not new SDKs.
let target = (import ./minimal-build-profiles.nix).handmade.targets.simulator;
in {
  include = map (sdk: { inherit sdk target; run = 48537300016; })
    [ "noai-darling-resolved" "darling-nix-headers" ];
}
