let
  sources = import ./ci/sources.nix;
  llvmTool = source: sources.llvmPackage sources.lock.buildLLVM.${source};
  zigReleases = builtins.listToAttrs (map (version: {
    name = "zig-darwin-0" + version;
    value = let release = sources.zigReleases.${version}; in control {
      kind = "layout";
      inherit (release) nixpkgs package release;
      layout = {
        "usr/include" = "lib/zig/libc/include/" + release.headers;
        "usr/lib/libSystem.tbd" = "lib/zig/libc/darwin/libSystem.tbd";
      };
    };
  }) (builtins.filter (version: sources.zigReleases.${version} ? headers) (builtins.attrNames sources.zigReleases)));
  mini = sources.sdkReleases.minidarwin;
  miniReleases = builtins.listToAttrs (map (version: {
    name = "minidarwin-" + version;
    value = control {
      kind = "archive"; root = "sdk"; sourceKey = "minidarwin" + version;
      verifier = "scripts/mdrootfs.py";
    }
      // mini.versions.${version} // {
        inherit (mini) repo;
        targets = builtins.attrNames mini.versions.${version}.assets;
      };
  }) (builtins.attrNames mini.versions));
  miniAligned = miniReleases.minidarwin-21 // {
    stubPreparation = {
      base = "minidarwin-21";
      versions = [ "1356.0.0" "1.0.0" ];
    };
  };
  open = sources.sdkReleases.osxcross-open;
  openReleases = builtins.listToAttrs (builtins.concatMap (version:
    map (variant: {
      name = "osxcross-open-" + (builtins.replaceStrings [ "." ] [ "" ] version + "-") + variant;
      value = control { kind = "archive"; root = "MacOSX" + version + ".sdk"; } // {
        inherit (open) repo tag;
        # macOS SDKs before 11 lack Apple Silicon support.
        targets = if builtins.compareVersions version "11" < 0 then [ "simulator" ] else [ "device" "simulator" ];
        asset = {
          name = "MacOSX" + version + "-open" + (if variant == "core" then "-core" else "") + "-sdk-" + open.tag + ".tar.xz";
          sha256 = open.variants.${version}.${variant};
        };
      };
    }) (builtins.attrNames open.variants.${version})
  ) (builtins.attrNames open.variants));
  control = assembly: {
    # Unpacking an archive or staging original source files needs no
    # host-specific SDK builder. Package/distribution and generated SDKs
    # keep their conservative Linux host declaration.
    hosts = if assembly.kind == "archive"
      || (builtins.elem assembly.kind [ "tree" "layout" ]
        && assembly ? sourceKey && !(assembly ? package || assembly ? distribution))
      then [ "linux" "macos" ] else [ "linux" ];
    targets = [ "device" "simulator" ];
    inherit assembly;
  };
  targeted = assembly: control assembly // { targets = builtins.attrNames (assembly.triples or assembly.builds); };
  # Partial controls retain original headers and exports without completion or retargeting.
  partial = sourceKey: targets: layout:
    control { kind = "layout"; inherit sourceKey layout; } // { inherit targets; };
  registry = {
    gamepack-mini = partial "gamepack-mini" [ "device" "simulator" ] { "usr/include" = "tools/winbuild/darwin-stubs/include"; };
    refract-own-sdk = partial "refract-ios" [ "device" ] { "usr/include" = "tools/ios-minimal-sdk/include"; "usr/lib" = "tools/ios-minimal-sdk/lib"; };
    mine-darwin = partial "mine-darwin" [ "device" "simulator" ] { "usr/include" = "sdk/include"; };
    scion-darwin = partial "scion-darwin" [ "device" "simulator" ] { "usr/include" = "sdk/darwin/usr/include"; };
    finch-headers = partial "finch" [ "device" ] { "usr/include" = "userland/sdk/include"; };
    apple-oss-libc = partial "apple-oss-libc" [ "device" "simulator" ] { "usr/include" = "include"; };
    apple-oss-xnu = partial "apple-oss-xnu" [ "device" "simulator" ] { "usr/include" = "bsd"; };
    darling-libc = partial "darling-libc" [ "device" "simulator" ] { "usr/include" = "include"; };
    apple-oss-libpthread = partial "apple-oss-libpthread" [ "device" "simulator" ] { "usr/include" = "include"; };
    apple-oss-libmalloc = partial "apple-oss-libmalloc" [ "device" "simulator" ] { "usr/include" = "include"; };
    apple-oss-libplatform = partial "apple-oss-libplatform" [ "device" "simulator" ] { "usr/include" = "include"; };
    apple-oss-libdispatch = partial "apple-oss-libdispatch" [ "device" "simulator" ] { "usr/include/dispatch" = "dispatch"; "usr/include/os" = "os"; };
    swift-corelibs-dispatch = partial "swift-corelibs-dispatch" [ "device" "simulator" ] { "usr/include/dispatch" = "dispatch"; "usr/include/os" = "os"; };
    pli-darwin = partial "pli-darwin" [ "device" "simulator" ] { "usr/lib/libSystem.tbd" = "platform/darwin-sdk/usr/lib/libSystem.tbd"; };
    zero-csharp-darwin = partial "zero-csharp-darwin" [ "simulator-arm64" ] { "usr/lib/libSystem.tbd" = "mac/libSystem.tbd"; };
    darwinator = partial "darwinator" [ "simulator" ] { "usr/lib/libSystem.tbd" = "tests/macho-toolchain/timer/libSystem.tbd"; };
    xnuwin = partial "xnuwin" [ "simulator" ] { "usr/lib/libSystem.tbd" = "test/libSystem.tbd"; };
    rocosmo-darwin = partial "rocosmo-darwin" [ "device" "simulator" ] { "usr/lib/libSystem.tbd" = "probes/p2_native_targets/macos-sysroot/usr/lib/libSystem.tbd"; };
    wintosh-darwin = partial "wintosh-darwin" [ "simulator" ] { "usr/lib/libSystem.tbd" = "wintosh-windows/tests/fixtures/hello/libSystem.tbd"; };
    dyn-ios = partial "dyn-ios" [ "device" "simulator" "simulator-arm64" ] { "usr/lib/libSystem.tbd" = "runtime/libSystem.tbd"; };
    neverd-ios = partial "neverd-ios" [ "device" "simulator" ] { "usr/lib/libSystem.tbd" = "unittests/emulation/fixtures/darwin_libsystem.tbd"; };
    poopterm-tcc = partial "poopterm-tcc" [ "device" ] { "usr/include" = "ios/packages/tcc/include"; };
    morpheus-headers = partial "morpheus" [ "device" "simulator" ] { "usr/include" = "darwin-libs/libmorpheussys/include/sdk"; };
    gnustep-libobjc2 = partial "gnustep-libobjc2" [ "device" "simulator" ] { "usr/include/objc" = "objc"; };
    gnustep-base = partial "gnustep-base" [ "device" "simulator" ] { "usr/include" = "Headers"; };
    vinix-ios = partial "vinix-ios" [ "device" ] { "usr/lib/libSystem.tbd" = "examples/ios-2048/sdk/libSystem.tbd"; };
    vinix-calculator = partial "vinix-ios" [ "device" ] { "usr/lib/libSystem.tbd" = "examples/ios-calculator/api/libSystem.tbd"; };
    vphone-linux-sdk = partial "vphone-linux-sdk" [ "device" ] { "usr/lib/libSystem.tbd" = "tools/guestbench/nosdk/libSystem.tbd"; };
    librecompat-headers = partial "librecompat" [ "device" "simulator" ] { "usr/include" = "install-include"; };
    darling-cocotron = partial "darling-cocotron" [ "device" "simulator" ] { "usr/include" = "CoreGraphics/include"; };
    vibedarling-headers = partial "vibedarling" [ "simulator" ] { "usr/include" = "basic-headers"; };
    noai-darling-headers = partial "noai-darling" [ "simulator" ] { "usr/include" = "basic-headers"; };
    rosemary-headers = partial "rosemary" [ "device" ] { "usr/include" = "crates/darwin/src/rosemary/example_extension"; };
    # Use PadMint's original module SDK, without app-derived imports or header repairs.
    padmint = control { kind = "padmint"; sourceKey = "padmint"; }
      // { targets = [ "device" ]; };
    # These are source-only header controls. Never run the firmware-based setup.
    omarchy-headers = control { kind = "tree"; sourceKey = "omarchy"; root = "sdk-free/headers"; }
      // { targets = [ "device" ]; };
    apple-oss-objc4 = partial "objc4" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/objc" = "runtime";
    };
    # Original checked-in overlays, not complete generated SDKs. No firmware,
    # proprietary SDK, upstream live fetches or fabricated missing declarations.
    graphics-gd-ios = partial "graphics-gd" [ "device" ] {
      "usr/include" = "cmd/gd/internal/builder/bundled/ios/include";
      "usr/lib" = "cmd/gd/internal/builder/bundled/ios/lib";
      "System/Library/Frameworks" = "cmd/gd/internal/builder/bundled/ios/Frameworks";
    };
    graphics-gd-macos = partial "graphics-gd" [ "simulator" "simulator-arm64" ] {
      "usr/include" = "cmd/gd/internal/builder/bundled/macos/include";
      "usr/lib" = "cmd/gd/internal/builder/bundled/macos/lib";
      "System/Library/Frameworks" = "cmd/gd/internal/builder/bundled/macos/Frameworks";
    };
    xenolith-open-overlay = partial "xenolith" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include" = "runtime/toolchains/target-apple/open/sysroot/include_libc";
      "usr/lib" = "runtime/toolchains/target-apple/open/sysroot/usr/lib";
      "System" = "runtime/toolchains/target-apple/open/sysroot/System";
    };
    anyfs-frameworks = partial "anyfs" [ "simulator" "simulator-arm64" ] {
      "System/Library/Frameworks" = "scripts/macho/sdk-stubs/Frameworks";
    };
    # Public component headers, not complete SDKs or repaired sysroots.
    apple-oss-blocks = partial "apple-oss-libclosure" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/Block.h" = "Block.h";
      "usr/include/Block_private.h" = "Block_private.h";
    };
    apple-oss-commoncrypto = partial "apple-oss-commoncrypto" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/CommonCrypto" = "include";
    };
    apple-oss-cctools-headers = partial "apple-oss-cctools-headers" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/mach-o" = "include/mach-o";
    };
    apple-oss-dyld-headers = partial "apple-oss-dyld-headers" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/mach-o" = "include/mach-o";
    };
    apple-oss-corefoundation = partial "apple-oss-corefoundation" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/CoreFoundation" = ".";
    };
    swift-corefoundation = partial "swift-corelibs-foundation" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/CoreFoundation" = "Sources/CoreFoundation/include";
    };
    apple-oss-iokituser = partial "apple-oss-iokituser" [ "device" "simulator" "simulator-arm64" ] {
      "usr/include/IOKit/IOKitLib.h" = "IOKitLib.h";
      "usr/include/IOKit/IOCFPlugIn.h" = "IOCFPlugIn.h";
      "usr/include/IOKit/IOCFSerialize.h" = "IOCFSerialize.h";
      "usr/include/IOKit/IOCFUnserialize.h" = "IOCFUnserialize.h";
      "usr/include/IOKit/IODataQueueClient.h" = "IODataQueueClient.h";
    };
    apple = { hosts = [ "macos" ]; targets = builtins.attrNames (import ./minimal-build-profiles.nix).handmade.targets; };
    isim = control { kind = "tree"; distribution = "isim-distribution"; root = "sdk"; }
      // { targets = [ "simulator" ]; };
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
      }; };
    # Darling supplies original Mach-O dylibs, not retargetable text stubs.
    # Its upstream Nix build disables i386; probe only the Intel simulator.
    darling = control { kind = "tree"; sourceKey = "darling";
      package = "darlingPackages.sdk"; root = ""; }
      // { targets = [ "simulator" ]; };
    puredarwin = control { kind = "tree"; sourceKey = "puredarwin"; package = "toolchain.apple-sdk"; root = "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"; };
    # The upstream loader generates x86_64 macOS exports only.
    bitten-darwin = targeted {
      kind = "make"; sourceKey = "bitten";
      tools = [ (llvmTool "bitten" "clang") ];
      makeFlags = [ "CC=gcc" "CLANG=clang" ];
      builds.simulator = {
        buildFlags = [ "build/MacOSX.sdk/.stamp" "build/sdk/libSystem.tbd" ];
        layout = {
          "usr/include" = "build/MacOSX.sdk/usr/include";
          "usr/lib/libSystem.tbd" = "build/sdk/libSystem.tbd";
        };
      };
    };
    # Original macOS libraries are a cross-platform negative control.
    tinygo-macos = targeted {
      kind = "make"; sourceKey = "tinygo";
      tools = map (llvmTool "tinygo") [ "clang-unwrapped" "lld" ];
      makeFlags = [ "CLANG=clang" ];
      builds = builtins.mapAttrs (_: root: {
        buildFlags = [ root ];
        layout.usr = root + "/usr";
      }) { device = "sysroot-macos-arm64"; simulator = "sysroot-macos-x86_64"; };
    };
    # Synthetic upstream linker fixture, not a complete or independent SDK.
 } // miniReleases // openReleases // zigReleases // {
    # Prepared variants share the verified r21 archive, not new SDKs.
    minidarwin-21-retargeted = miniReleases.minidarwin-21 // {
      stubPreparation.base = "minidarwin-21";
    };
    minidarwin-21-aligned = miniAligned;
  }
  // builtins.listToAttrs (map (version: {
    name = "llvm" + version + "-simulator-fixture";
    value = control { kind = "tree"; inherit ((import ./ci/lit-suite.nix).matching.${version}) sourceKey;
      root = "lld/test/MachO/Inputs/iPhoneSimulator.sdk"; }
      // { targets = [ "simulator" "simulator-arm64" ]; };
  }) (import ./ci/lit-suite.nix).versions);
in registry
