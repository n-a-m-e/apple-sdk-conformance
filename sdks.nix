# Candidate definitions, not compatibility results. No SDK sources are vendored.
rec {
  nixpkgs = "github:NixOS/nixpkgs/300bae71132bafa9129482de1f63f66e7dd22543";
  candidates = {
    isim = {
      source = "github:kolabs-dev/isim/a9d8a1b82ef570e925c3d950706c8e8447f59a91";
      release = "0.36.0";
      licence = "Apache-2.0";
      provenance = "Upstream self-authored simulator SDK; third-party notices included in release.";
      target = "x86_64-apple-ios17.0-simulator";
      reference = "isim/HelloCounter";
      enabled = true;
    };
    omarchy = {
      source = "github:joshuaswarren/omarchy-apple-dev/acc1ece48ca05a67d2e185b0114cce2d060056f4";
      provenance = "Self-authored headers plus public objc4 headers and link stubs derived from Apple firmware or a device.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "Audit provenance and pin firmware build and setup dependencies; not an entirely open-source SDK.";
    };
    padmint = {
      source = "github:chrissotraidis/padmint/2b97cc091e591e18c2c853534196490f9013ed2c";
      provenance = "Upstream limited native game-toolchain headers, not a full SwiftUI SDK.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "No verified Linux route for the PadMint SwiftUI library app; distinguish game builder from reference app.";
    };
    graphics-gd = {
      source = "github:quaadgras/graphics.gd/ee47783dabebc22945f5586ef4901a92c3aca14e";
      provenance = "Upstream bundled stubs and Zig/LLD route; provenance audit pending.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "Full application qualification requires an official reference; separate SDK header probes are enabled.";
      probe = "graphics-gd";
    };
    apple-sdk-gen = {
      source = "github:cerisier/apple-sdk-gen/0828b2e9f76e8ef2fd92174516b2cb860a9499ff";
      licence = "Apache-2.0 (generator; generated input provenance is separate)";
      provenance = "Public Apple documentation API, Apple OSS headers, and upstream symbol lists; do not download Xcode or Swift runtime for this probe.";
      target = "arm64-apple-ios";
      enabled = false;
      probe = "apple-sdk-gen";
      blocker = "Live documentation inputs are not locked; generated SDK and compile results are exploratory.";
    };
    openuikit = {
      source = "github:Vercantez/openuikit/f039b1a9deb61fcfd97018f1f17e84cee9769b13";
      provenance = "Reimplemented UIKit/Foundation and Mach-O runtime.";
      target = "Linux runtime compatibility";
      enabled = false;
      blocker = "No root licence verified; review SDK construction and target before executing.";
    };
    oneios = {
      source = "github:akshaynexus/OneiOS/c79291798d0e15f790a8cdde35e1c6827ed287d9";
      provenance = "Firmware-derived symbol stubs and native runtime project.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "Firmware provenance and dependencies need audit; ordinary Linux build uses Apple SDK.";
    };
    pinball-mini = {
      source = "github:ReiniShari/Pinball-NS/0d69d288e0904d550a0243c5ab4db00b425e82b0";
      provenance = "Upstream mini SDK and generated link stubs.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "No verified root licence; obtain permission and qualify official reference first.";
    };
  };
  # Independent Linux-only exploratory SDK probes, not full-app qualification.
  probeMatrix = {
    include = builtins.concatLists (map (sdk:
      map (replica: { inherit sdk replica; }) [ 1 2 ]
    ) (builtins.filter (sdk: candidates.${sdk} ? probe) (builtins.attrNames candidates)));
  };
  # The first experiment uses the same upstream Objective-C fixture on both
  # systems and the same simulator architecture. Device payloads are separate.
  matrix = {
    include = builtins.concatLists (map (replica: [
      { inherit replica; sdk = "apple"; os = "macos-26"; }
      { inherit replica; sdk = "isim"; os = "ubuntu-24.04"; }
    ]) [ 1 2 ]);
  };
}
