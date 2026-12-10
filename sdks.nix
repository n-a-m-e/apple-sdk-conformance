# Candidate definitions, not compatibility results. No SDK sources are vendored.
rec {
  nixpkgs = "github:NixOS/nixpkgs/300bae71132bafa9129482de1f63f66e7dd22543";
  candidates = {
    isim = {
      source = "github:kolabs-dev/isim/a9d8a1b82ef570e925c3d950706c8e8447f59a91";
      release = "0.36.0";
      releaseSha256 = "d8c53a24daa9eddbad0bc8e51efe93d3854c9f2d868f3d7f452102aa34746520";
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
      blocker = "SwiftUI library app remains unqualified; the native module probe uses the upstream OSS SDK.";
      probe = "padmint";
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
    touchhle = {
      source = "github:touchHLE/common-3.0-sdk/508e1eba3fd254ed6d0c6880fb555733b41e0d2c";
      release = "v0.3.7";
      licence = "MPL-2.0 build system; APSL and other component licences";
      provenance = "Open-source iPhone OS 3.0 SDK and cctools.";
      target = "armv7-apple-ios3.0";
      enabled = false;
      probe = "touchhle";
      fixture = "github:touchHLE/zlib-dylib/1e0e03ce0040815b678d96f5c6e8a2f08e98fe2f";
      fixtureDependency = "github:apple-oss-distributions/zlib/7dd274bea0b688056058df7cddee918583bd893d";
      blocker = "Legacy ARM32; no modern iOS qualification. Release digest must be permanently pinned.";
    };
    tinygo-macos = {
      source = "github:tinygo-org/macos-minimal-sdk/f692f37e1f8a665cabcf876fd069ec219b158586";
      provenance = "APSL/BSD Darwin headers and link-only libSystem.";
      target = "arm64-apple-macos";
      enabled = false;
      blocker = "macOS-only Darwin control, not a modern iOS SDK.";
    };
    puredarwin = {
      source = "github:PureDarwin/PureDarwin/bbecbe3375280cf6770da6c95cc261ab8a46bee3";
      provenance = "Open-source Darwin SDK assembled by upstream Nix definitions.";
      target = "Darwin/macOS";
      enabled = false;
      blocker = "Darwin control; not a verified iOS UIKit SDK.";
    };
    osxcross = {
      source = "github:tpoechtrager/osxcross/b33c43447090a204d16faa54b0cbeccd063b8c5c";
      provenance = "Optional open SDK, distinct from proprietary Apple SDKs.";
      target = "macOS";
      enabled = false;
      blocker = "macOS-oriented; not a verified modern iOS sysroot.";
    };
    scalino = {
      source = "github:lolgab/scalino/a39c81b21c42ac3a8e14d50f835b989db36a90e2";
      provenance = "Zig Darwin libc headers and generated libSystem/libobjc stubs.";
      target = "macOS";
      enabled = false;
      blocker = "macOS sysroot only; not a modern UIKit SDK.";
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
