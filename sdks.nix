let
  sources = import ./ci/sources.nix;
  pin = sources.uri;
  zig = version: headers: control {
    kind = "zig-darwin"; package = "zig_0_" + version; inherit headers;
  };
  mini = sources.sdkReleases.minidarwin;
  miniReleases = builtins.listToAttrs (map (version: {
    name = if version == "21" then "minidarwin" else "minidarwin-" + version;
    value = {
      inherit (mini) repo;
      kind = "release"; host = "linux"; stage = "retargeted";
      targets = [ "device" "simulator" ];
      assembly = { kind = "verified-minidarwin"; sourceKey = "minidarwin" + version; source = pin ("minidarwin" + version); };
    } // mini.versions.${version};
  }) (builtins.attrNames mini.versions));
  open = sources.sdkReleases.osxcross-open;
  openReleases = builtins.listToAttrs (builtins.concatMap (version:
    map (variant: {
      name = "osxcross-open-" + (if version == "26.5" then "" else builtins.replaceStrings [ "." ] [ "" ] version + "-") + variant;
      value = {
        inherit (open) repo tag;
        kind = "release"; host = "linux"; stage = "retargeted";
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
    kind = "assembled"; host = "linux"; stage = "retargeted";
    targets = [ "device" "simulator" ];
    inherit assembly;
  };
in {
  nixpkgs = sources.nixpkgs;
  candidates = {
    apple = { kind = "installed"; host = "macos"; targets = [ "device" "simulator" "simulator-arm64" ]; stage = "original"; };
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
    # Darling supplies original Mach-O dylibs, not retargetable text stubs.
    # Its upstream Nix build disables i386; probe only the Intel simulator.
    darling = {
      kind = "assembled"; host = "linux"; stage = "original";
      targets = [ "simulator" ];
      assembly = { kind = "upstream-package"; sourceKey = "darling";
        source = pin "darling"; package = "darlingPackages.sdk"; root = ""; };
    };
    puredarwin = control { kind = "upstream-package"; source = pin "puredarwin"; package = "toolchain.apple-sdk"; root = "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"; };
    zig-darwin-014 = zig "14" "any-macos-any";
    zig-darwin-015 = zig "15" "any-macos-any";
    zig-darwin-016 = zig "16" "any-darwin-any";
    zig-darwin-full = zig "17" "any-darwin-any";
    # The upstream loader generates x86_64 macOS exports only.
    bitten-darwin = (control { kind = "bitten"; source = pin "bitten"; }) // {
      targets = [ "simulator" ];
    };
    tinygo-macos = control { kind = "tinygo"; source = pin "tinygo"; };
    # Synthetic upstream linker fixture, not a complete or independent SDK.
    llvm22-simulator-fixture = {
      kind = "assembled"; host = "linux"; stage = "original";
      targets = [ "simulator" "simulator-arm64" ];
      assembly = { kind = "source-tree"; sourceKey = "lit22";
        root = "lld/test/MachO/Inputs/iPhoneSimulator.sdk"; };
    };
  } // miniReleases // openReleases;
}
