# Upstream application definitions. Identity comes from the existing flake lock.
let
  lock = builtins.fromJSON (builtins.readFile ./flake.lock);
  metadata = {
    padmint = { name = "PadMint"; buildSystem = "xcodegen-swift"; };
    kmp-app-template = { name = "KMP App Template"; buildSystem = "gradle-kotlin-swift"; };
    people-in-space = { name = "PeopleInSpace"; buildSystem = "gradle-kotlin-swift"; };
    day-showcase = { name = "Day Showcase"; buildSystem = "day-rust-swift"; };
    omarchy-apple-dev = { name = "Omarchy SwiftUI example"; buildSystem = "xcodegen-swift"; };
    graphics-gd = {
      name = "graphics.gd HelloWorld";
      buildSystem = "graphics-gd";
      fixture = "github:quaadgras/graphics.gd/cb9adea684265b53f7eabb6bb5d1d6d616649197";
      fixturePath = "1d/helloworld";
      # The SDK bundled in the pinned sample module graph differs from the
      # separately registered engine SDK source. Keep both identities visible.
      fixtureModuleRevision = "9f2dea9536b4";
      officialRoute = "mixed";
    };
    isim = {
      name = "HelloCounter";
      buildSystem = "native-objc";
      fixturePath = "isim/samples/HelloCounter/HelloCounter";
      executable = "HelloCounter";
      deviceDeploymentTarget = "15.0";
      simulatorDeploymentTarget = "17.0";
    };
  };
in (builtins.mapAttrs (name: node: metadata.${name} // {
  source = lock.nodes.${node}.locked;
}) lock.nodes.root.inputs) // (import ./kotlin-references.nix)
