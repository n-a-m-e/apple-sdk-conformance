# Component diagnostics are intentionally not complete independent SDK builds.
# All C probes use the same source/target/profile as Handmade C.
let
  candidates = (import ./sdks.nix).candidates;
  profile = (import ./minimal-build-profiles.nix).handmade;
  adapters = {
    # Compilation recovery lanes retain the original reference and profile.
    # Platform selection is an SDK header input, not an object rewrite.
    noai-darling-platform-c = { candidate = "noai-darling"; mode = "darling-platform"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" ".gitmodules" "LICENSE" ]; simulatorOnly = true; };
    darling-nix-platform-c = { candidate = "darling-nix"; upstream = "github:darlinghq/darling/f3217a0edabdcc32378b8fb10e7b25f2f864f271"; mode = "darling-platform"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" ".gitmodules" "LICENSE" ]; simulatorOnly = true; };
    # Public-source assemblies and overlays are explicit composite controls.
    gamepack-posix-overlay = { candidate = "gamepack-mini"; mode = "oss-assembly"; paths = [ "tools/winbuild/darwin-stubs/include" "tools/winbuild/darwin-stubs/README.md" "LICENSE" ]; };
    pthread-resolved = { candidate = "apple-oss-libpthread"; mode = "oss-component"; paths = [ "include" ]; header = "pthread/pthread.h"; deviceOnly = true; };
    malloc-resolved = { candidate = "apple-oss-libmalloc"; mode = "oss-component"; paths = [ "include" ]; header = "malloc/malloc.h"; deviceOnly = true; };
    libplatform-resolved = { candidate = "apple-oss-libplatform"; mode = "oss-component"; paths = [ "include" ]; header = "os/lock.h"; deviceOnly = true; };
    dispatch-resolved = { candidate = "apple-oss-libdispatch"; mode = "oss-component"; paths = [ "dispatch" "os" "LICENSE" ]; header = "dispatch/dispatch.h"; includeRoot = "."; deviceOnly = true; };
    swift-dispatch-resolved = { candidate = "swift-corelibs-dispatch"; mode = "oss-component"; paths = [ "dispatch" "os" "LICENSE" ]; header = "dispatch/dispatch.h"; includeRoot = "."; deviceOnly = true; };
    apple-oss-libc-assembled = { candidate = "apple-oss-libc"; mode = "oss-assembly"; paths = [ "include" "APPLE_LICENSE" ]; };
    finch-oss-overlay = { candidate = "finch"; mode = "oss-assembly"; paths = [ "userland/sdk/include" "userland/sdk/README.md" "LICENSE-MIT" "LICENSE-APACHE" ]; };
    darling-libc-resolved = { candidate = "darling-libc"; upstream = candidates.darling.source; mode = "darling-libc-overlay"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" ".gitmodules" "LICENSE" ]; simulatorOnly = true; };
    librecompat-scion-overlay = { candidate = "librecompat"; mode = "librecompat-overlay"; paths = [ "install-include" "README.md" "LICENSE" ]; };
    zig-darwin-headers = { candidate = "zig-darwin"; mode = "zig-headers"; paths = [ "LICENSE" ]; };
    zig-darwin-013 = { candidate = "zig-darwin"; upstream = "github:ziglang/zig/cf90dfd3098bef5b3c22d5ab026173b3c357f2dd"; mode = "zig-sdk"; paths = [ "LICENSE" "lib/libc/include/any-macos-any" "lib/libc/darwin/libSystem.tbd" ]; deviceOnly = true; };
    zig-darwin-014 = { candidate = "zig-darwin"; upstream = "github:ziglang/zig/d03a147ea0a590ca711b3db07106effc559b0fc6"; mode = "zig-sdk"; paths = [ "LICENSE" "lib/libc/include/any-macos-any" "lib/libc/darwin/libSystem.tbd" ]; deviceOnly = true; };
    zig-darwin-015 = { candidate = "zig-darwin"; upstream = "github:ziglang/zig/e4cbd752c8c05f131051f8c873cff7823177d7d3"; mode = "zig-sdk"; paths = [ "LICENSE" "lib/libc/include/any-macos-any" "lib/libc/darwin/libSystem.tbd" ]; deviceOnly = true; };
    zig-darwin-full = { candidate = "zig-darwin"; mode = "zig-sdk"; paths = [ "LICENSE" ]; };
    apple-oss-libmalloc = { mode = "header-syntax"; paths = [ "include" ]; header = "malloc/malloc.h"; };
    apple-oss-libdispatch = { mode = "header-syntax"; paths = [ "dispatch" "os" "LICENSE" ]; header = "dispatch/dispatch.h"; includeRoot = "."; };
    swift-corelibs-dispatch = { mode = "header-syntax"; paths = [ "dispatch" "os" "LICENSE" ]; header = "dispatch/dispatch.h"; includeRoot = "."; };
    # MiniCompiler's generated tables depend on the application externs.
    # Inspect that algorithm without treating it as an independent SDK.
    minicompiler-contract = { candidate = "minicompiler-darwin"; mode = "source-contract"; paths = [ "src/stubs.mc" "LICENSE" ]; hostOnly = true; };
    poopterm-tcc = { mode = "headers"; paths = [ "ios/packages/tcc/include" "LICENSE" "THIRD_PARTY_NOTICES" ]; deviceOnly = true; };
    darwinator = { mode = "stub-directory"; paths = [ "tests/macho-toolchain/timer/libSystem.tbd" "LICENSE" "NOTICE" ]; simulatorOnly = true; };
    xnuwin = { mode = "stub-directory"; paths = [ "test/libSystem.tbd" "LICENSE" ]; simulatorOnly = true; };
    darling-resolved = { candidate = "darling"; mode = "darling-headers"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" ".gitmodules" "LICENSE" ]; simulatorOnly = true; };
    vibedarling-resolved = { candidate = "vibedarling"; mode = "darling-headers"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" ".gitmodules" "LICENSE" ]; simulatorOnly = true; };
    padmint-headers = { candidate = "padmint"; mode = "padmint-headers"; paths = [ "padmint" "LICENSE" ]; deviceOnly = true; };
    noai-darling-resolved = { candidate = "noai-darling"; mode = "darling-headers"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" ".gitmodules" "LICENSE" ]; simulatorOnly = true; };
    # The stand-alone Darwin Nix package is blocked at evaluation. Probe
    # exactly the Darling source revision used by that upstream package,
    # separately from its complete Nix SDK build.
    darling-nix-headers = { candidate = "darling-nix"; upstream = "github:darlinghq/darling/f3217a0edabdcc32378b8fb10e7b25f2f864f271"; mode = "darling-headers"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" ".gitmodules" "LICENSE" ]; simulatorOnly = true; };
    morpheus-declaration-control = { candidate = "morpheus"; mode = "declaration-control"; paths = [ "darwin-libs/libmorpheussys/include/sdk" ]; };
    refract-declaration-control = { candidate = "refract-ios"; mode = "declaration-control"; paths = [ "tools/ios-minimal-sdk/include" "LICENSE" ]; deviceOnly = true; };
    rocosmo-darwin = { mode = "stub-directory"; paths = [ "probes/p2_native_targets/macos-sysroot/usr/lib/libSystem.tbd" "LICENSE" ]; };
    wintosh-darwin = { mode = "stub-directory"; paths = [ "wintosh-windows/tests/fixtures/hello/libSystem.tbd" "LICENSE-WINTOSH-ORIGINAL-MIT.txt" ]; simulatorOnly = true; };
    apple-oss-libpthread = { mode = "header-syntax"; paths = [ "include" ]; header = "pthread/pthread.h"; };
    darling-libc = { mode = "headers"; paths = [ "include" "APPLE_LICENSE" "README.md" ]; };
    vibedarling = { mode = "header-syntax"; paths = [ "basic-headers" "LICENSE" ]; header = "TargetConditionals.h"; };
    darling = { mode = "header-syntax"; paths = [ "basic-headers" "LICENSE" ]; header = "TargetConditionals.h"; };
    noai-darling-platform = { candidate = "noai-darling"; mode = "header-syntax"; paths = [ "basic-headers" "LICENSE" ]; header = "TargetConditionals.h"; };
    darling-cocotron = { mode = "header-syntax"; paths = [ "CoreGraphics/include" "LICENSE" "THIRD-PARTY-NOTICES.md" ]; header = "CoreGraphics/CGGeometry.h"; };
    apple-oss-libplatform = { mode = "header-syntax"; paths = [ "include" "LICENSE" ]; header = "os/lock.h"; };
    mine-darwin = { mode = "headers"; paths = [ "sdk/include" "LICENSE" "THIRD_PARTY_NOTICES.md" ]; };
    bitten-darwin = { mode = "bitten-sdk"; paths = [ "sdk/include" "Makefile" "src" "tools/gen-tbd.sh" "frameworks/Foundation/bn_http.h" "LICENSE" ]; simulatorOnly = true; };
    apple-oss-xnu = { mode = "headers"; paths = [ "bsd" "APPLE_LICENSE" ]; };
    morpheus-dylib = { candidate = "morpheus"; mode = "dylib-inspect"; paths = [ "darwin-libs/prefix/usr/lib/libSystem.B.dylib" "scripts/build-darwin-libs.sh" ]; deviceOnly = true; };
    morpheus = { mode = "headers"; paths = [ "darwin-libs/libmorpheussys/include/sdk" ]; };
    morpheus-library = { candidate = "morpheus"; mode = "library-objects"; paths = [ "darwin-libs/libmorpheussys/src" "darwin-libs/libmorpheussys/include" "scripts/build-darwin-libs.sh" ]; deviceOnly = true; };
    pli-darwin = { mode = "stub-directory"; paths = [ "platform/darwin-sdk/usr/lib/libSystem.tbd" "LICENSE" ]; };
    zero-csharp-darwin = { mode = "stub-directory"; paths = [ "mac/libSystem.tbd" "LICENSE" ]; deviceOnly = true; };
    scion-darwin = { mode = "headers"; paths = [ "sdk/darwin/usr/include" "README.md" "LICENSE" "licenses" ]; };
    kova-darwin = { mode = "audit"; paths = [ "README.md" "LICENSE" "toolchain-sdk.lock.json" "scripts/build_sysroot_stubs.py" "tests/linker_self_contained/test_sysroot_stubs.py" ]; };
    apple-oss-libc = { mode = "headers"; paths = [ "include" ]; };
    llvm-test-sdks = { mode = "linker"; paths = [ "lld/test/MachO/Inputs/iPhoneSimulator.sdk/usr/lib" ]; simulatorOnly = true; };
    silk-darwin = { mode = "silk-linker"; paths = [ "compiler/src/driver/DarwinLink.silk" ]; };
    anyfs-darwin = { mode = "framework"; paths = [ "scripts/macho/sdk-stubs" ]; };
    # Upstream fixed device stubs, not application-derived imports.
    vinix-ios = { mode = "stub-directory"; paths = [ "examples/ios-2048/sdk" ]; deviceOnly = true; };
    refract-ios = { mode = "stub-directory"; paths = [ "tools/ios-minimal-sdk/lib" ]; deviceOnly = true; };
    vphone-linux-sdk = { mode = "stub-directory"; paths = [ "tools/guestbench/nosdk" ]; deviceOnly = true; };
    kakehashi = { mode = "dylib-inspect"; paths = [ "crates/kh-runtime/resources/libSystem.B.dylib" "crates/kh-libsystem" "scripts/stage-libsystem.sh" ]; deviceOnly = true; };
    dyn-ios = { mode = "stub-directory"; paths = [ "runtime/libSystem.tbd" "LICENSE" ]; };
    neverd-ios = { mode = "stub-directory"; paths = [ "unittests/emulation/fixtures/darwin_libsystem.tbd" "LICENSE" ]; };
    omxcode-ios = { mode = "stub-directory"; paths = [ "apple/sdk/ios/libSystem.tbd" "LICENSE" ]; deviceOnly = true; };
    streamside-ios = { mode = "stub-directory"; paths = [ "stubs/libSystem.tbd" "LICENSE" ]; deviceOnly = true; };
    vinix-calculator = { candidate = "vinix-ios"; mode = "stub-directory"; paths = [ "examples/ios-calculator/api/libSystem.tbd" "LICENSE" ]; deviceOnly = true; };
    refract-own-sdk = { candidate = "refract-ios"; mode = "headers-and-stub"; paths = [ "tools/ios-minimal-sdk/include" "tools/ios-minimal-sdk/lib" "LICENSE" ]; deviceOnly = true; };
    refract-headers = { candidate = "refract-ios"; mode = "headers"; paths = [ "tools/ios-minimal-sdk/include" "LICENSE" ]; deviceOnly = true; };
    finch = { mode = "headers"; paths = [ "userland/sdk/include" "userland/sdk/README.md" "LICENSE-MIT" "LICENSE-APACHE" ]; };
    asteros = { mode = "headers"; paths = [ "userland/libc/include" "THIRD_PARTY_LICENSES.md" "LICENSE" ]; simulatorOnly = true; };
    burdettie-os = { mode = "rust-registrations"; paths = [ "crates/libsystem-shims/src" "README.md" ]; };
    darwin-port = { mode = "host-shim"; paths = [ "src" "LICENSE" "README.md" ]; deviceOnly = true; };
    noai-darling = { mode = "headers"; paths = [ "Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include" "basic-headers" "LICENSE" ".gitmodules" ]; simulatorOnly = true; };
    open-apple-macros = { mode = "audit"; paths = [ "README.md" "LICENSE.md" "Package.swift" ]; };
    # Evidence-only audits: do not execute unreviewed upstream builders or
    # download Apple SDKs; these are not counted as runnable SDK adapters.
    historical-nixpkgs-darwin = { mode = "nix-source-inventory"; paths = [ "pkgs/os-specific/darwin/apple-source-releases/Libc" "pkgs/os-specific/darwin/apple-source-releases/default.nix" "pkgs/os-specific/darwin/darwin-stubs/default.nix" ]; hostOnly = true; };
    darwinbuild = { mode = "manifest-inventory"; paths = [ "plists" "README" "LICENSE.txt" ]; hostOnly = true; };
    minicompiler-darwin = { mode = "audit"; paths = [ "src/stubs.mc" "src/sysroot.mc" "LICENSE" ]; };
    darnix = { mode = "audit"; paths = [ "nix/default.nix" "flake.nix" "README.md" ]; };
    openosx = { mode = "audit"; paths = [ "README.md" ]; };
    rosemary = { mode = "header-syntax"; paths = [ "crates/darwin/src/rosemary/example_extension" "README.md" ]; header = "rosemary_ffi.h"; deviceOnly = true; };
    librecompat = { mode = "headers"; paths = [ "install-include" "README.md" "LICENSE" ]; };
    rasmalai-darwin = { mode = "rust-fixture-linker"; paths = [ "compiler/linker/tests/macho_link.rs" "LICENSE" ]; };
    arcan-darwin = { mode = "zig-object"; paths = [ "src/platform/darwin/libc_darwin.zig" "COPYING" ]; deviceOnly = true; };
    gnustep-libobjc2 = { mode = "header-syntax"; paths = [ "objc" "ABIDoc" "COPYING" ]; header = "runtime.h"; language = "objective-c"; };
    gnustep-base = { mode = "header-syntax"; paths = [ "Headers" "COPYING.LIB" ]; header = "Foundation/Foundation.h"; language = "objective-c"; };
  };
  # Multiple components of one upstream project remain variants, not new SDKs.
  lanes = id: let a = adapters.${id}; candidate = a.candidate or id; in
    if a.mode == "audit" || (a.hostOnly or false) then [ { sdk = id; target = "none"; replica = 1; inherit (a) mode paths; inherit (candidates.${candidate}) source; header = ""; language = "c"; includeRoot = ""; } ]
    else builtins.concatLists (map (target: map (replica: {
      sdk = id; inherit target replica; inherit (a) mode paths; source = a.upstream or candidates.${candidate}.source;
      header = a.header or ""; language = a.language or "c"; includeRoot = a.includeRoot or "";
    }) [ 1 2 ]) (if a.simulatorOnly or false then [ profile.targets.simulator ] else if a.deviceOnly or false then [ profile.targets.device ] else [ profile.targets.device profile.targets.simulator ]));
in {
  inherit adapters;
  # Reuse already-audited runnable adapters, not source-contract or firmware routes.
  classicClean = [ "bitten-darwin" "zig-darwin-full" "refract-own-sdk" "mine-darwin" "scion-darwin" "finch" "asteros" "darling-resolved" "darling-nix-platform-c" "noai-darling-platform-c" "pli-darwin" "zero-csharp-darwin" "darwinator" "xnuwin" "rocosmo-darwin" "wintosh-darwin" "vinix-ios" "vphone-linux-sdk" "dyn-ios" "neverd-ios" "omxcode-ios" "streamside-ios" "llvm-test-sdks" "silk-darwin" "rasmalai-darwin" ];
  zigHistory = [ "zig-darwin-013" "zig-darwin-014" "zig-darwin-015" "padmint-headers" ];
  recent = [ "apple-oss-libmalloc" "apple-oss-libdispatch" "swift-corelibs-dispatch" "minicompiler-contract" "zig-darwin-full" ];
  compileRecovery = [ "zig-darwin-headers" "padmint-headers" "noai-darling-resolved" "darling-nix-headers" "morpheus-declaration-control" "refract-declaration-control" ];
  hashRecovery = [ "noai-darling-platform-c" "darling-nix-platform-c" ];
  remainingCompile = [ "gamepack-posix-overlay" "pthread-resolved" "malloc-resolved" "libplatform-resolved" "dispatch-resolved" "swift-dispatch-resolved" ];
  sourceRecovery = [ "apple-oss-libc-assembled" "finch-oss-overlay" "darling-libc-resolved" ];
  matrix.include = builtins.concatLists (map lanes (builtins.attrNames adapters));
}
