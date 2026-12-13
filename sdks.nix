let
  sources = import ./ci/sources.nix;
  zigReleases = builtins.listToAttrs (map (version: {
    name = "zig-darwin-0" + version;
    value = control (sources.zigReleases.${version} // { kind = "zig-darwin"; });
  }) (builtins.attrNames sources.zigReleases));
  mini = sources.sdkReleases.minidarwin;
  miniReleases = builtins.listToAttrs (map (version: {
    name = "minidarwin-" + version;
    value = control { kind = "verified-minidarwin"; sourceKey = "minidarwin" + version; }
      // mini.versions.${version} // {
        inherit (mini) repo;
        targets = builtins.attrNames mini.versions.${version}.assets;
      };
  }) (builtins.attrNames mini.versions));
  open = sources.sdkReleases.osxcross-open;
  openReleases = builtins.listToAttrs (builtins.concatMap (version:
    map (variant: {
      name = "osxcross-open-" + (builtins.replaceStrings [ "." ] [ "" ] version + "-") + variant;
      value = control { kind = "archive"; root = "MacOSX" + version + ".sdk"; } // {
        inherit (open) repo tag;
        targets = if builtins.substring 0 3 version == "10." then [ "simulator" ] else [ "device" "simulator" ];
        asset = {
          name = "MacOSX" + version + "-open" + (if variant == "core" then "-core" else "") + "-sdk-" + open.tag + ".tar.xz";
          sha256 = open.variants.${version}.${variant};
        };
      };
    }) (builtins.attrNames open.variants.${version})
  ) (builtins.attrNames open.variants));
  control = assembly: {
    host = "linux"; retargetMethod = "stubs";
    targets = [ "device" "simulator" ];
    inherit assembly;
  };
  targeted = assembly: control assembly // { targets = builtins.attrNames assembly.triples; };
in {
    apple = { host = "macos"; targets = [ "device" "simulator" "simulator-arm64" ]; retargetMethod = "none"; };
    isim = {
      host = "linux"; targets = [ "simulator" ]; retargetMethod = "none";
      assembly = { kind = "package-tree"; package = "isim-distribution"; root = "sdk"; };
    };
    ravynos = control { kind = "archive"; root = "ravynOS.platform/Developer/SDKs/ravynOS.sdk"; }
      // sources.sdkReleases.ravynos // { targets = [ "simulator" ]; };
    # macOS-origin SDKs are diagnostic controls, not genuine iOS SDKs.
    scalino = targeted { kind = "scalino"; sourceKey = "scalino"; triples = {
      device = "aarch64-apple-darwin";
      simulator = "x86_64-apple-darwin";
    }; };
    # Upstream generates target-specific libc/Objective-C stubs from open Darwin headers;
    # these are not full iOS SDKs or evidence of UIKit/SwiftUI availability.
    scalino-ios = targeted { kind = "scalino"; sourceKey = "scalino"; triples = {
        device = "aarch64-apple-ios";
        simulator = "x86_64-apple-ios-simulator";
        simulator-arm64 = "aarch64-apple-ios-simulator";
      }; } // { retargetMethod = "none"; };
    # Darling supplies original Mach-O dylibs, not retargetable text stubs.
    # Its upstream Nix build disables i386; probe only the Intel simulator.
    darling = {
      host = "linux"; retargetMethod = "none";
      targets = [ "simulator" ];
      assembly = { kind = "upstream-package"; sourceKey = "darling";
        package = "darlingPackages.sdk"; root = ""; };
    };
    puredarwin = control { kind = "upstream-package"; sourceKey = "puredarwin"; package = "toolchain.apple-sdk"; root = "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"; };
    # The upstream loader generates x86_64 macOS exports only.
    bitten-darwin = (control { kind = "bitten"; sourceKey = "bitten"; }) // {
      targets = [ "simulator" ];
    };
    tinygo-macos = (targeted {
      kind = "tinygo"; sourceKey = "tinygo";
      triples = {
        device = "arm64-apple-macos11";
        simulator = "x86_64-apple-macos10.12";
      };
    }) // {
      retargetMethod = "build";
    };
    # Synthetic upstream linker fixture, not a complete or independent SDK.
 } // miniReleases // openReleases // zigReleases
  // builtins.listToAttrs (map (version: {
    name = "llvm" + version + "-simulator-fixture";
    value = {
      host = "linux"; retargetMethod = "none";
      targets = [ "simulator" "simulator-arm64" ];
      assembly = { kind = "source-tree"; sourceKey = "lit" + version;
        root = "lld/test/MachO/Inputs/iPhoneSimulator.sdk"; };
    };
  }) (builtins.attrNames sources.llvmReleases))
