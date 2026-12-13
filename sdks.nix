let
  sources = import ./ci/sources.nix;
  pin = sources.uri;
  zig = version: headers: control {
    kind = "zig-darwin"; package = "zig_0_" + version; inherit headers;
  };
  mini = sources.sdkReleases.minidarwin;
  miniReleases = builtins.listToAttrs (map (version: {
    name = "minidarwin-" + version;
    value = {
      inherit (mini) repo;
      kind = "release"; host = "linux"; retargetMethod = "stubs";
      targets = [ "device" "simulator" ];
      assembly = { kind = "verified-minidarwin"; sourceKey = "minidarwin" + version; source = pin ("minidarwin" + version); };
    } // mini.versions.${version};
  }) (builtins.attrNames mini.versions));
  open = sources.sdkReleases.osxcross-open;
  openReleases = builtins.listToAttrs (builtins.concatMap (version:
    map (variant: {
      name = "osxcross-open-" + (builtins.replaceStrings [ "." ] [ "" ] version + "-") + variant;
      value = {
        inherit (open) repo tag;
        kind = "release"; host = "linux"; retargetMethod = "stubs";
        targets = if builtins.substring 0 3 version == "10." then [ "simulator" ] else [ "device" "simulator" ];
        assembly = { kind = "archive"; root = "MacOSX" + version + ".sdk"; };
        asset = {
          name = "MacOSX" + version + "-open" + (if variant == "core" then "-core" else "") + "-sdk-" + open.tag + ".tar.xz";
          sha256 = open.variants.${version}.${variant};
        };
      };
    }) (builtins.attrNames open.variants.${version})
  ) (builtins.attrNames open.variants));
  control = assembly: {
    kind = "assembled"; host = "linux"; retargetMethod = "stubs";
    targets = [ "device" "simulator" ];
    inherit assembly;
  };
in {
    apple = { kind = "installed"; host = "macos"; targets = [ "device" "simulator" "simulator-arm64" ]; retargetMethod = "none"; };
    isim = {
      kind = "release"; host = "linux"; targets = [ "simulator" ]; retargetMethod = "none";
      assembly = { kind = "distribution"; root = "sdk"; };
    } // sources.sdkReleases.isim;
    ravynos = {
      kind = "release"; host = "linux"; targets = [ "simulator" ]; retargetMethod = "stubs";
      assembly = { kind = "archive"; root = "ravynOS.platform/Developer/SDKs/ravynOS.sdk"; };
    } // sources.sdkReleases.ravynos;
    # macOS-origin SDKs are diagnostic controls, not genuine iOS SDKs.
    scalino = control { kind = "scalino"; sourceKey = "scalino"; source = pin "scalino"; triples = {
      device = "aarch64-apple-darwin";
      simulator = "x86_64-apple-darwin";
    }; };
    # Upstream generates target-specific libc/Objective-C stubs from open Darwin headers;
    # these are not full iOS SDKs or evidence of UIKit/SwiftUI availability.
    scalino-ios = {
      kind = "assembled"; host = "linux"; retargetMethod = "none";
      targets = [ "device" "simulator" "simulator-arm64" ];
      assembly = { kind = "scalino"; sourceKey = "scalino"; source = pin "scalino"; triples = {
        device = "aarch64-apple-ios";
        simulator = "x86_64-apple-ios-simulator";
        simulator-arm64 = "aarch64-apple-ios-simulator";
      }; };
    };
    # Darling supplies original Mach-O dylibs, not retargetable text stubs.
    # Its upstream Nix build disables i386; probe only the Intel simulator.
    darling = {
      kind = "assembled"; host = "linux"; retargetMethod = "none";
      targets = [ "simulator" ];
      assembly = { kind = "upstream-package"; sourceKey = "darling";
        source = pin "darling"; package = "darlingPackages.sdk"; root = ""; };
    };
    puredarwin = control { kind = "upstream-package"; sourceKey = "puredarwin"; source = pin "puredarwin"; package = "toolchain.apple-sdk"; root = "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"; };
    zig-darwin-014 = zig "14" "any-macos-any";
    zig-darwin-015 = zig "15" "any-macos-any";
    zig-darwin-016 = zig "16" "any-darwin-any";
    zig-darwin-017 = zig "17" "any-darwin-any";
    # The upstream loader generates x86_64 macOS exports only.
    bitten-darwin = (control { kind = "bitten"; sourceKey = "bitten"; source = pin "bitten"; }) // {
      targets = [ "simulator" ];
    };
    tinygo-macos = (control { kind = "tinygo"; sourceKey = "tinygo"; source = pin "tinygo"; }) // {
      retargetMethod = "build";
    };
    # Synthetic upstream linker fixture, not a complete or independent SDK.
    llvm22-simulator-fixture = {
      kind = "assembled"; host = "linux"; retargetMethod = "none";
      targets = [ "simulator" "simulator-arm64" ];
      assembly = { kind = "source-tree"; sourceKey = "lit22"; source = pin "lit22";
        root = "lld/test/MachO/Inputs/iPhoneSimulator.sdk"; };
    };
} // miniReleases // openReleases
