let
  sources = import ./ci/sources.nix;
  pin = sources.uri;
  zig = version: headers: control {
    kind = "zig-darwin"; package = "zig_0_" + version; inherit headers;
  };
  control = assembly: {
    kind = "assembled"; host = "linux"; stage = "retargeted";
    targets = [ "device" "simulator" ];
    inherit assembly;
  };
in {
  nixpkgs = sources.nixpkgs;
  candidates = {
    apple = { kind = "installed"; host = "macos"; targets = [ "device" "simulator" "simulator-arm64" ]; stage = "original"; };
    minidarwin = {
      kind = "release"; host = "linux"; targets = [ "device" "simulator" ]; stage = "retargeted";
      assembly = { kind = "archive"; root = "find-unistd"; };
    } // sources.sdkReleases.minidarwin;
    isim = {
      kind = "release"; host = "linux"; targets = [ "simulator" ]; stage = "original";
      assembly = { kind = "archive"; root = "isim-0.36.0-linux-x86_64/sdk"; };
    } // sources.sdkReleases.isim;
    ravynos = {
      kind = "release"; host = "linux"; targets = [ "simulator" ]; stage = "retargeted";
      assembly = { kind = "archive"; root = "find-unistd"; };
    } // sources.sdkReleases.ravynos;
    # macOS-origin SDKs are diagnostic controls, not genuine iOS SDKs.
    scalino = control { kind = "scalino"; source = pin "scalino"; };
    # Upstream generates target-specific libc/Objective-C stubs from open Darwin headers;
    # these are not full iOS SDKs or evidence of UIKit/SwiftUI availability.
    scalino-ios = {
      kind = "assembled"; host = "linux"; stage = "original";
      targets = [ "device" "simulator" "simulator-arm64" ];
      assembly = { kind = "scalino"; source = pin "scalino"; triples = {
        device = "aarch64-apple-ios";
        simulator = "x86_64-apple-ios-simulator";
        simulator-arm64 = "aarch64-apple-ios-simulator";
      }; };
    };
    puredarwin = control { kind = "upstream-package"; source = pin "puredarwin"; package = "toolchain.apple-sdk"; root = "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"; };
    zig-darwin-014 = zig "14" "any-macos-any";
    zig-darwin-015 = zig "15" "any-macos-any";
    zig-darwin-016 = zig "16" "any-darwin-any";
    zig-darwin-full = zig "17" "any-darwin-any";
    tinygo-macos = control { kind = "tinygo"; source = pin "tinygo"; };
    # Synthetic upstream linker fixture, not a complete or independent SDK.
    llvm22-simulator-fixture = {
      kind = "assembled"; host = "linux"; stage = "original";
      targets = [ "simulator" "simulator-arm64" ];
      assembly = { kind = "source-tree"; sourceKey = "lit22";
        root = "lld/test/MachO/Inputs/iPhoneSimulator.sdk"; };
    };
  };
}
