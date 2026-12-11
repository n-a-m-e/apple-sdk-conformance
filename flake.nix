{
  description = "Upstream-only Apple SDK conformance references";

  # Source-only inputs, resolved to immutable upstream commits. No vendoring.
  inputs = {
    day-showcase = {
      url = "github:daybrite/Day-Showcase/a7c1d151061435bb2f0e359787dd9d67330c2705";
      flake = false;
    };
    omarchy-apple-dev = {
      url = "github:joshuaswarren/omarchy-apple-dev/acc1ece48ca05a67d2e185b0114cce2d060056f4";
      flake = false;
    };
    kmp-app-template = {
      url = "github:Kotlin/KMP-App-Template/6b6d09e4f3f5e845116422d59b658791ed6149c6";
      flake = false;
    };
    people-in-space = {
      url = "github:joreilly/PeopleInSpace/2db46a039837989b3a9337a56bab832318c05fa4";
      flake = false;
    };
    isim = {
      url = "github:kolabs-dev/isim/a9d8a1b82ef570e925c3d950706c8e8447f59a91";
      flake = false;
    };
    graphics-gd = {
      url = "github:quaadgras/graphics.gd/ee47783dabebc22945f5586ef4901a92c3aca14e";
      flake = false;
    };
    padmint = {
      url = "github:chrissotraidis/padmint/2b97cc091e591e18c2c853534196490f9013ed2c";
      flake = false;
    };
  };

  outputs = { self, ... }:
    let pkgs = (builtins.getFlake (import ./sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
    in {
      # Host-only preparation, never application or SDK build outputs.
      packages.x86_64-linux = let c = import ./ci/cctools-packages.nix; in { host-tapi = c.tapi; host-dispatch = c.dispatch; };
      checks.x86_64-linux = import ./ci/flake-checks.nix { inherit pkgs; };
      apps.x86_64-linux.plan = { type = "app"; program = "${import ./ci/plan-command.nix { inherit pkgs; }}/bin/conformance-plan"; };
    };
}
