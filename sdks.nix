# Candidate definitions, not compatibility results. No SDK sources are vendored.
rec {
  nixpkgs = "github:NixOS/nixpkgs/300bae71132bafa9129482de1f63f66e7dd22543";
  candidates = {
    isim = {
      application = { scope = "application"; targets = [ "simulator-x86_64" ]; adapter = "isim-simulator"; };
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
      application = { scope = "policy-blocked"; targets = [ "device-arm64" ]; reason = "Full linking normally needs firmware-derived stubs; header-only experiment is separate."; };
      source = "github:joshuaswarren/omarchy-apple-dev/acc1ece48ca05a67d2e185b0114cce2d060056f4";
      provenance = "Self-authored headers plus public objc4 headers and link stubs derived from Apple firmware or a device.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "Full linking requires firmware-derived stubs; the independent header-only probe excludes those inputs.";
      additionalProbe = "ios-headers";
      objc4 = "github:apple-oss-distributions/objc4/fb265098298302243cd7eeaa1f63f0ba7786dd9a";
    };
    padmint = {
      application = { scope = "native-module"; targets = [ "device-arm64" ]; };
      source = "github:chrissotraidis/padmint/2b97cc091e591e18c2c853534196490f9013ed2c";
      provenance = "Upstream limited native game-toolchain headers, not a full SwiftUI SDK.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "SwiftUI library app remains unqualified; the native module probe uses the upstream OSS SDK.";
      probe = "padmint";
    };
    graphics-gd = {
      application = { scope = "application"; targets = [ "device-arm64" ]; adapter = "graphics-gd"; };
      source = "github:quaadgras/graphics.gd/ee47783dabebc22945f5586ef4901a92c3aca14e";
      provenance = "Upstream bundled stubs and Zig/LLD route; provenance audit pending.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "Full application qualification requires an official reference; separate SDK header probes are enabled.";
      probe = "graphics-gd";
    };
    apple-sdk-gen = {
      application = { scope = "generated-sdk"; targets = [ "device-arm64" ]; adapter = "generated-headers"; };
      source = "github:cerisier/apple-sdk-gen/0828b2e9f76e8ef2fd92174516b2cb860a9499ff";
      licence = "Apache-2.0 (generator; generated input provenance is separate)";
      provenance = "Public Apple documentation API, Apple OSS headers, and upstream symbol lists; do not download Xcode or Swift runtime for this probe.";
      target = "arm64-apple-ios";
      enabled = false;
      probe = "apple-sdk-gen";
      blocker = "Live documentation inputs are not locked; generated SDK and compile results are exploratory.";
    };
    openuikit = {
      application = { scope = "policy-blocked"; targets = [  ]; reason = "License and SDK target not verified."; };
      source = "github:Vercantez/openuikit/f039b1a9deb61fcfd97018f1f17e84cee9769b13";
      provenance = "Reimplemented UIKit/Foundation and Mach-O runtime.";
      target = "Linux runtime compatibility";
      enabled = false;
      blocker = "No root licence verified; review SDK construction and target before executing.";
    };
    oneios = {
      application = { scope = "policy-blocked"; targets = [ "device-arm64" ]; reason = "Firmware or proprietary SDK provenance unresolved."; };
      source = "github:akshaynexus/OneiOS/c79291798d0e15f790a8cdde35e1c6827ed287d9";
      provenance = "Firmware-derived symbol stubs and native runtime project.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "Firmware provenance and dependencies need audit; ordinary Linux build uses Apple SDK.";
    };
    touchhle = {
      application = { scope = "legacy"; targets = [ "device-armv7" ]; };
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
      application = { scope = "macos"; targets = [ "macos-arm64" ]; };
      source = "github:tinygo-org/macos-minimal-sdk/f692f37e1f8a665cabcf876fd069ec219b158586";
      provenance = "APSL/BSD Darwin headers and link-only libSystem.";
      target = "arm64-apple-macos";
      enabled = false;
      blocker = "macOS-only Darwin control, not a modern iOS SDK.";
      additionalProbe = "macos-native";
    };
    puredarwin = {
      application = { scope = "macos"; targets = [ "macos-arm64" ]; };
      source = "github:PureDarwin/PureDarwin/bbecbe3375280cf6770da6c95cc261ab8a46bee3";
      provenance = "Open-source Darwin SDK assembled by upstream Nix definitions.";
      target = "Darwin/macOS";
      enabled = false;
      blocker = "Darwin control; not a verified iOS UIKit SDK.";
    };
    osxcross = {
      application = { scope = "macos"; targets = [ "macos-arm64" ]; };
      source = "github:tpoechtrager/osxcross/b33c43447090a204d16faa54b0cbeccd063b8c5c";
      provenance = "Optional open SDK, distinct from proprietary Apple SDKs.";
      target = "macOS";
      enabled = false;
      blocker = "macOS-oriented; not a verified modern iOS sysroot.";
    };
    osxcross-open = {
      application = { scope = "macos"; targets = [ "macos-arm64" ]; };
      source = "github:tpoechtrager/osxcross-open-sdk/82b266db60eb0053012a1c7fc0230386f2cf88de";
      licence = "GPL-2.0-only generator; 0BSD authored headers/stubs; component licences";
      provenance = "Upstream generator uses public Apple OSS releases, LLVM, and independently authored headers and stubs; upstream manifests pin component commits.";
      target = "arm64-apple-macos26.5";
      enabled = false;
      additionalProbe = "macos-native";
      blocker = "macOS core SDK; not iOS or UIKit.";
    };
    xenolith-open = {
      application = { scope = "macos"; targets = [ "macos-arm64" ]; };
      source = "github:XenolithEngine/xenolith-engine/16f88a394bc751a67557e4ed286169b8dbaf7d97";
      provenance = "Upstream open-sysroot.mk uses Apple OSS headers and upstream authored overlay/link stubs; some upstream symbol lists were validated against SDK.";
      target = "arm64-apple-macos14.5";
      enabled = false;
      additionalProbe = "macos-native";
      blocker = "Only macOS +open is supported upstream. Ordinary iOS targets require Apple SDK; some upstream tags/branch are not content-locked.";
    };
    zig-darwin = {
      application = { scope = "macos"; targets = [ "macos-arm64" ]; };
      source = "github:ziglang/zig/18ce961fca33704095d3d09ddbc34703164812d0";
      licence = "MIT compiler; individual bundled libc component licences";
      provenance = "Use the Zig package pinned by Nixpkgs, its bundled Darwin headers and link stubs; inspected upstream revision is research provenance, not the package revision.";
      target = "arm64-apple-macos11";
      enabled = false;
      additionalProbe = "macos-native";
      blocker = "Bundled Darwin libc control, not a full iOS SDK; no UIKit.";
    };
    darling = {
      application = { scope = "runtime"; targets = [ "macos-runtime" ]; };
      source = "github:darlinghq/darling/d89c54491800b0f0e0c3aa20ffeeb32e3786a92e";
      provenance = "Darwin/macOS compatibility runtime from Apple OSS and open framework replacements; SDK assembly uses numerous upstream dependencies.";
      target = "Darwin/macOS runtime";
      enabled = false;
      blocker = "Not an iOS device SDK; inspect separately packaged SDK and dependency closure before enabling.";
      research = { scope = "component-audit"; };
    };
    apple-internal-headers = {
      application = { scope = "policy-blocked"; targets = [  ]; reason = "License and header provenance unverified."; };
      source = "github:Torrekie/apple_internal_sdk/eea62c4aec62808bc10c5ce94727c2ff12c3a333";
      provenance = "Guessed internal Darwin/iOS headers; complete licence and provenance not established.";
      target = "Darwin/iOS header supplements";
      enabled = false;
      blocker = "No root licence verified; no build or download of SDK contents in CI.";
    };
    scalino = {
      application = { scope = "macos"; targets = [ "macos-arm64" ]; };
      source = "github:lolgab/scalino/a39c81b21c42ac3a8e14d50f835b989db36a90e2";
      provenance = "Zig Darwin libc headers and generated libSystem/libobjc stubs.";
      target = "macOS";
      enabled = false;
      blocker = "macOS sysroot only; not a modern UIKit SDK.";
    };
    gamepack-mini = {
      application = { scope = "native-module"; targets = [ "device-arm64" "simulator-x86_64" ]; };
      source = "github:HFYKratos/3ds2apple/f555c7ebfe76653b676e7eaf4757fc8fbfb12f97";
      licence = "Apache-2.0; LLVM Apache-2.0 with LLVM exception";
      provenance = "Upstream hand-authored ISO C stub headers and native GamePack builder. No game ROM, firmware or Xcode input.";
      target = "arm64-apple-ios16.0 and x86_64-apple-ios16.0-simulator";
      enabled = false;
      iosModuleProbe = "gamepack";
      blocker = "Native dynamic-library modules only; dynamic_lookup defers imports to host; not a full UIKit or standalone app SDK.";
    };
    kuna-minimal-objc = {
      application = { scope = "native-module"; targets = [ "device-arm64" ]; };
      source = "github:noelo-lab/kuna/7b341790e20a2994dd19a4eb14525951d0406ab3";
      licence = "Apache-2.0";
      provenance = "Upstream documented two-file ObjectiveC stand-in and Swift fixture, no Apple SDK. Reuse exact upstream recipe, without Docker.";
      target = "arm64-apple-ios16.0";
      enabled = false;
      iosModuleProbe = "swift-objc";
      blocker = "Minimal compiler fixture, not a general Swift SDK; uses dynamic_lookup and parse-stdlib; Nix compiler version differs from upstream Swift 6.0.";
    };
    ipab = {
      application = { scope = "policy-blocked"; targets = [ "device-arm64" ]; reason = "Requires a mirrored Apple SDK."; };
      source = "github:mezyqq/ios-compiler-for-linux/70ad180c4ee76f2ed5063b6aa4990257e173ecb7";
      licence = "GPL-3.0";
      provenance = "Open-source build orchestration, but downloads SDK from xybp888/iOS-SDKs mirror.";
      target = "arm64-apple-ios";
      enabled = false;
      blocker = "Requires an Apple SDK mirror; not a compliant independent open SDK candidate.";
    };
    theros-recovery = {
      application = { scope = "legacy"; targets = [ "device-armv7" ]; };
      source = "github:Bitcrusher32/theros-monumental-wsl-toolkit/8ccedc06fcc1bda63033b6ae31bb5cacbe50070b";
      provenance = "Upstream legacy ARMv7 toolchain recovery; public appliance has no SDK, full pipeline needs separately supplied iPhoneOS SDK.";
      target = "armv7-apple-ios";
      enabled = false;
      blocker = "Toolchain-only appliance; generated link aids are not full SDK; not enabled.";
    };
    cacao = {
      application = { scope = "runtime"; targets = [ "linux-runtime" ]; };
      source = "github:PureSwift/Cacao/da069f6c93e4e22e06bdd2154ef92ac63e1901d3";
      provenance = "Pure Swift cross-platform UIKit implementation, primarily useful for host runtime API compatibility.";
      target = "Linux runtime compatibility";
      enabled = false;
      blocker = "Not an independent iOS device Mach-O sysroot.";
    };
    openswiftui = {
      application = { scope = "runtime"; targets = [ "linux-runtime" ]; };
      source = "github:OpenSwiftUIProject/OpenSwiftUI/896071ae5e5e28eccee87d901ed121b8c094c81f";
      provenance = "Open SwiftUI framework implementation; potential framework-level compatibility control.";
      target = "Linux runtime compatibility";
      enabled = false;
      blocker = "Not a device SDK; upstream warns against production use.";
    };
    ravynos = {
      application = { scope = "macos"; targets = [ "macos-x86_64" ]; };
      source = "github:ravynsoft/ravynos/04d903b97e3d6a13792a2701c284d99441803ec8";
      release = "SDK_0.7.0.1";
      releaseRepository = "ravynsoft/ravynos";
      releaseAssets.x86_64 = { name = "SDK_0.7.0.1.tar.xz"; sha256 = "9d6cd47b156c5cda0e2333814d0b267703ec5980fcbd700607747d3c08fbb7d8"; };
      provenance = "Upstream publishes an explicitly open SDK/KDK, including incomplete libSystem; release digest and contents must be recorded before qualification.";
      target = "x86_64-apple-darwin";
      enabled = false;
      blocker = "macOS-origin SDK, experimental retarget only; independently audit release components.";
      research = { scope = "release-retarget"; };
    };
    minidarwin = {
      application = { scope = "macos"; targets = [ "macos-arm64" "macos-x86_64" ]; };
      source = "github:microlift/minidarwin/53f1e23cd4ab3a49d926e3dd9a06f7e66b4385af";
      release = "v21.0.0";
      releaseRepository = "microlift/minidarwin";
      releaseAssets = {
        arm64 = { name = "minidarwin-sdk-aarch64-r21.tar.gz"; sha256 = "a01922e617075558f5f0f609e6a4fba68a334fd8eef442256cbe8c3c80d6d30f"; };
        x86_64 = { name = "minidarwin-sdk-x86_64-r21.tar.gz"; sha256 = "0e43735673b3dfaecea82bda1627d9bff89ba6c00f930620760b3ac081331745"; };
      };
      provenance = "Upstream reproducible Nix build of Apple OSS sources; SDK headers and TBDs emitted from the built rootfs. Published SDK can be consumed from Linux.";
      target = "Darwin/macOS 26";
      enabled = false;
      blocker = "Darwin-only upstream build; Linux tests consume release assets, not official Apple SDK; release digests and licences must be audited.";
      research = { scope = "release-retarget"; };
    };
    historical-nixpkgs-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:NixOS/nixpkgs/205fd4226592cc83fd4c0885a3e4c9c400efabb5";
      provenance = "Historical Darwin packaging contains Apple OSS component derivations; audit the entire dependency closure before use.";
      target = "Darwin/macOS";
      enabled = false;
      blocker = "Identify independently source-built libc headers and linker inputs; exclude proprietary SDK packages.";
      research = { scope = "component-audit"; };
    };
    darwinbuild = {
      application = { scope = "research-only"; targets = []; };
      source = "github:macosforge/darwinbuild/056f0d8ba94c78b53da8b1e7f9d82d7563974612";
      provenance = "Apple historical open-source Darwin build tooling and header staging.";
      target = "historical Darwin";
      enabled = false;
      blocker = "Identify a reusable open header/sysroot recipe and compatible architectures; no modern iOS claim.";
      research = { scope = "header-assembly-audit"; };
    };
    silk-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:silk-lang/silk/2a50c925bba091f44bf96cb1e5de2d59ac27ce38";
      provenance = "Upstream documents its own libSystem stub for both macOS architectures.";
      target = "Darwin/macOS";
      enabled = false;
      blocker = "Locate reusable upstream stub and verify licence; linker-only control, not independent C SDK.";
      research = { scope = "linker-control"; };
    };
    minicompiler-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:minicompiler/mc/01b07ed538bfdea0aacecd0dd6e28b117b74ed0a";
      provenance = "Upstream compiler has Darwin sysroot/linking support; inspect actual stub creation and inputs.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Do not use fixture-derived exports as independent SDK evidence; audit reusable stub and headers.";
      research = { scope = "linker-control"; };
    };
    darnix = {
      application = { scope = "research-only"; targets = []; };
      source = "github:jonhermansen/darnix/6ccf3657033a780e6d8c317a9aaac6ad9a570e52";
      provenance = "Upstream Nix-based Darwin/XNU system.";
      target = "Darwin/macOS";
      enabled = false;
      blocker = "Check whether its sysroot is independently source-built and usable without proprietary SDK inputs.";
      research = { scope = "component-audit"; };
    };
    openosx = {
      application = { scope = "policy-blocked"; targets = []; };
      source = "github:XSLabs/OpenOSX/a556c6c58811c8a61a815d9f1537f8192952001c";
      provenance = "Darwin components derived from PureDarwin; normal build explicitly requires a proprietary Apple SDK.";
      target = "Darwin/macOS";
      enabled = false;
      blocker = "No execution until independent open component path is established; shared PureDarwin lineage must be disclosed.";
      research = { scope = "component-audit"; };
    };
    darling-nix = {
      application = { scope = "research-only"; targets = []; };
      source = "github:nixie-dev/darling-nix/e72040940bf77b308782cb99bfc382ef920448de";
      provenance = "Darwin SDK from Darling pinned source f3217a0edabdcc32378b8fb10e7b25f2f864f271; independent packaging, not independent library ancestry.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Nix derivation provides separate sdk output; attempt Linux build, inspect dependency closure and confirm headers/stubs before qualification.";
      research = { scope = "sdk-assembly"; family = "darling"; };
    };
    morpheus = {
      application = { scope = "research-only"; targets = []; };
      source = "github:johndpope/morpheus/9915957bd64e0bae8aa44bdad7b3454c84e7b883";
      provenance = "Independent Darwin ABI libraries including libSystem, Objective-C and CoreFoundation. Upstream script uses Xcode and SDK linking for parts of its normal build.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Isolate freestanding open source components; do not use existing proprietary SDK-linked build route as an independent SDK.";
      research = { scope = "library-control"; family = "morpheus"; };
    };
    rosemary = {
      application = { scope = "research-only"; targets = []; };
      source = "github:microlift/rosemary/3135216cf97d7d86a30c0e1ecaef03909677b298";
      provenance = "Darwin compatibility runtime with Rust implementations of frameworks; related to MiniDarwin.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Find independently reusable headers or ABI libraries; runtime-only until validated.";
      research = { scope = "runtime-control"; family = "minidarwin"; };
    };
    llvm-test-sdks = {
      application = { scope = "research-only"; targets = []; };
      source = "github:llvm/llvm-project/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1";
      provenance = "Synthetic upstream LLD Mach-O test SDKs, including MacOSX.sdk and iPhoneSimulator.sdk, with limited exports and reexport tests.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Linker-only negative control; existing stubs lack the complete Handmade C imports; never count as full SDK.";
      research = { scope = "linker-control"; family = "llvm"; };
    };
    librecompat = {
      application = { scope = "research-only"; targets = []; };
      source = "github:Torrekie/librecompat/75b7bccb5ded925cb636414e7d650b17b4c4892a";
      provenance = "Darwin C API extension library with BSD, Apple OSS, musl and GNU-derived components.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Upstream instructions use an Apple SDK; audit component licenses and isolate headers/exports without that SDK.";
      research = { scope = "component-audit"; family = "librecompat"; };
    };
    rasmalai-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:rovelstars/rasmalai/f139b109360bf6388a95bdf815df6397297dd89a";
      provenance = "Documentation describes minimal target sysroot packs with libSystem.tbd and runtime archives.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Current README says non-Linux linking is unsupported; verify the actual pack contents, source and redistribution rights before execution.";
      research = { scope = "linker-control"; family = "rasmalai"; };
    };
    anyfs-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:xdqi/anyfs/f54109f43ae42acd1baaa0725c66b72867bbb495";
      provenance = "Zig Darwin sysroot plus upstream project-specific framework TBD stubs.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Use independently authored framework overlays as later controls; shares Zig base and is not a distinct C SDK.";
      research = { scope = "framework-control"; family = "zig"; };
    };
    arcan-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:letoram/arcan/6b8d9e0a3ebd2f243dc23514e5fbcf633148f525";
      provenance = "Zig Darwin C ABI bridge for errno, assert, stdio and other compatibility symbols.";
      target = "Darwin/Mach-O";
      enabled = false;
      blocker = "Not a standalone SDK; later ABI control only; do not change reference app or count a shimmed payload as original equality.";
      research = { scope = "abi-control"; family = "zig"; };
    };
    apple-oss-libc = {
      application = { scope = "research-only"; targets = []; };
      source = "github:apple-oss-distributions/Libc/71bbe350ab79eef58113991d817ccc6165061a64";
      provenance = "Apple public OSS Libc release, not an Xcode SDK; component shared by several SDK families.";
      target = "Darwin C headers";
      enabled = false;
      blocker = "Raw header control only; missing XNU and generated dependencies are intentionally reported.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    gnustep-libobjc2 = {
      application = { scope = "research-only"; targets = []; };
      source = "github:gnustep/libobjc2/bc03621032b5515ed4181a1587014ea34e265342";
      provenance = "Independent GNUstep Objective-C runtime and ABI headers.";
      target = "Objective-C runtime";
      enabled = false;
      blocker = "Not Apple libobjc or a C SDK; future Objective-C ABI control.";
      research = { scope = "abi-control"; family = "gnustep"; };
    };
    gnustep-base = {
      application = { scope = "research-only"; targets = []; };
      source = "github:gnustep/libs-base/079d06c3f997a613c24bfc3276855dda30b9d083";
      provenance = "GNUstep open Foundation implementation and headers.";
      target = "Foundation API/runtime";
      enabled = false;
      blocker = "Not an iOS SDK; future Foundation API control.";
      research = { scope = "framework-control"; family = "gnustep"; };
    };
    vinix-ios = {
      application = { scope = "research-only"; targets = []; };
      source = "github:vinixorg/vinix/7d9d29514c665f5b0a055d1eb6cf7963fd8808ba";
      provenance = "Upstream iOS 2048 and calculator examples have fixed libSystem, libobjc and framework stubs; repository GPL-2.0.";
      target = "ARM64 iOS";
      enabled = false;
      blocker = "Limited app-specific exports; test 2048 stub independently as shared-object linker control; calculator remains a separate future fixture.";
      research = { scope = "linker-control"; family = "vinix"; };
    };
    refract-ios = {
      application = { scope = "research-only"; targets = []; };
      source = "github:CelestialSayuki/refract/d3ae2dd035d5cc6b2279a14756fda306b6fe8ec2";
      provenance = "Upstream tools/ios-minimal-sdk provides C headers and fixed libSystem stub for Linux cross-linking; root GPL-3.0.";
      target = "ARM64 iOS";
      enabled = false;
      blocker = "Only inspect and link against the SDK text stub; do not run upstream device tooling. Missing sleep and other exports expected; component provenance audit remains separate.";
      research = { scope = "linker-control"; family = "refract"; };
    };
    vphone-linux-sdk = {
      application = { scope = "research-only"; targets = []; };
      source = "github:YahiaAngelo/vphone-linux/5c4e0ec33c0189ee10d484d965848b3b9d37e39f";
      provenance = "Upstream guest benchmark no-SDK directory contains prelude declarations, libSystem and CoreFoundation stubs; root MIT.";
      target = "ARM64 iOS";
      enabled = false;
      blocker = "Linker-only test of fixed upstream stubs; no guest image, firmware or virtualization tools used.";
      research = { scope = "linker-control"; family = "vphone"; };
    };
    kakehashi = {
      application = { scope = "research-only"; targets = []; };
      source = "github:wie-project/kakehashi/c267925245edb665c4787fc0a0aeecd061c63f0c";
      provenance = "Freestanding Rust kh-libsystem crate declares license-clean Darwin ABI replacements.";
      target = "ARM64 Darwin";
      enabled = false;
      blocker = "Audit the source and toolchain recipe before building an independent Mach-O library; upstream build uses a Mac.";
      research = { scope = "library-control"; family = "kakehashi"; };
    };
    finch = {
      application = { scope = "research-only"; targets = []; };
      source = "github:calebtrueman/finch/2d9b1bb1af57e14462e4621d194929188a8845b0";
      provenance = "Source-built Darwin userland and reimplemented frameworks; MIT/Apache project files.";
      target = "ARM64 Darwin";
      enabled = false;
      blocker = "Extract open userland inputs only; no proprietary bootstrap binaries or borrowed kernel extensions.";
      research = { scope = "component-audit"; family = "finch"; };
    };
    asteros = {
      application = { scope = "research-only"; targets = []; };
      source = "github:linuxkid473/AsterOS/808320ed512ea11c5af056899fdd40a4b8021326";
      provenance = "Source-built Darwin userland including libSystem and libobjc; normal SDK is a patched host Apple SDK.";
      target = "x86_64 Darwin 19";
      enabled = false;
      blocker = "Audit independent userland C sources only; normal SDK route is policy-blocked.";
      research = { scope = "component-audit"; family = "asteros"; };
    };
    burdettie-os = {
      application = { scope = "research-only"; targets = []; };
      source = "github:burdettadam/burdettie-os/b457afc211aeb01ecddea64ff4e9d7a26761aec3";
      provenance = "Rust Mach-O runtime, Objective-C and system shims; separate libc++ ABI experiment.";
      target = "Darwin runtime";
      enabled = false;
      blocker = "Runtime/ABI source audit; not standalone sysroot and no Docker execution.";
      research = { scope = "runtime-control"; family = "burdettie"; };
    };
    darwin-port = {
      application = { scope = "research-only"; targets = []; };
      source = "github:R0GUEEE/darwin-port/4eb3a23636781fde5528df5f4a508a286d505a8e";
      provenance = "Mach-O loader and libSystem ABI shim; compiler route requires user-supplied Apple SDK.";
      target = "ARM64 Darwin runtime";
      enabled = false;
      blocker = "Runtime-only source review; exclude SDK extraction and proprietary SDK routes.";
      research = { scope = "runtime-control"; family = "darwin-port"; };
    };
    noai-darling = {
      application = { scope = "research-only"; targets = []; };
      source = "github:NoAiDarling/NoAiDarling/48ba117390330a0af518e0d57b5a6d276e14e84d";
      provenance = "Darling fork with its own historical source state.";
      target = "Darwin runtime";
      enabled = false;
      blocker = "Shared Darling ancestry, not independent SDK family; compare assembly only after provenance and dependency review.";
      research = { scope = "component-audit"; family = "darling"; };
    };
    open-apple-macros = {
      application = { scope = "research-only"; targets = []; };
      source = "github:xtool-org/OpenAppleMacros/b29af51df1f1d6d4168c73955ad247ca1d1866ad";
      provenance = "Open implementation of Apple SDK macros aims for byte-identical expansion.";
      target = "Swift macro expansion";
      enabled = false;
      blocker = "Later Swift macro-specific control; not a C SDK, and use version-matched official reference.";
      research = { scope = "swift-macro-control"; family = "xtool"; };
    };
    dyn-ios = {
      application = { scope = "research-only"; targets = []; };
      source = "github:17robots/dyn/e18e7fbe85593031156d1c5852fbc7f4f1edae3b";
      provenance = "Fixed SDK-free libSystem export table for iOS device and simulator; upstream dual MIT/Apache license files.";
      target = "iOS/Mach-O";
      enabled = false;
      blocker = "Partial linker surface; compare original fixed symbols only.";
      research = { scope = "linker-control"; family = "dyn"; };
    };
    neverd-ios = {
      application = { scope = "research-only"; targets = []; };
      source = "github:NeverSight/NeverD/223fdd0ff1ceefbf9e78064277d04ced2a12eec4";
      provenance = "Synthetic Darwin emulation test libSystem stub, covering iOS and simulator.";
      target = "iOS/Mach-O";
      enabled = false;
      blocker = "Negative control for missing symbols; no emulator execution.";
      research = { scope = "linker-control"; family = "neverd"; };
    };
    omxcode-ios = {
      application = { scope = "research-only"; targets = []; };
      source = "github:abhisheksreesaila/omxcode/4c57744bced60536eb59d0871492497e00ac0170";
      provenance = "Fixed minimal ARM64 iOS stub in apple/sdk/ios.";
      target = "iOS/Mach-O";
      enabled = false;
      blocker = "App-specific subset; audit component license; no upstream build execution.";
      research = { scope = "linker-control"; family = "omxcode"; };
    };
    streamside-ios = {
      application = { scope = "research-only"; targets = []; };
      source = "github:BananaOnGitHub/Streamside/2f81a409c143644e3e2e11f016a3de970e49ef7b";
      provenance = "Fixed ARM64 iOS libSystem linker stub with 1336 current version and dispatch/Blocks imports.";
      target = "iOS/Mach-O";
      enabled = false;
      blocker = "Partial link-only control; audit provenance; no upstream app execution.";
      research = { scope = "linker-control"; family = "streamside"; };
    };
    pli-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:ross-shk/pli-llvm/bbcf0269a9b9521aa8b44f2a1b342634a5ccf610";
      provenance = "Upstream explicitly hand-authored libSystem stub, not copied from Apple SDK; fixed POSIX and compiler-runtime export table; Apache-2.0 project.";
      target = "macOS arm64 and x86_64";
      enabled = false;
      blocker = "Original macOS and explicit iOS platform retargeting linker-only experiments; no symbol additions.";
      research = { scope = "linker-control"; family = "pli"; };
    };
    zero-csharp-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:OnurGumus/zero-csharp/ed420b6a109d6e2b3c996551ec8283ed3e0a5e52";
      provenance = "Upstream own libSystem stand-in for SDK-free builds; fixed table includes sleep, write and stack guards; MIT project.";
      target = "macOS arm64 and arm64 iOS simulator";
      enabled = false;
      blocker = "Current shared profile has ARM64 device, not ARM64 simulator. Device retarget diagnostic only; preserve original targets.";
      research = { scope = "linker-control"; family = "zero-csharp"; };
    };
    scion-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:inigo99/scion/364787adb42c22da20ba3a2f76780ec1fa9b136d";
      provenance = "Upstream documents use of Apple open-source headers and no closed-source Apple SDK. Inspected unistd.h and sys/cdefs.h carry APSL notices.";
      target = "Darwin headers";
      enabled = false;
      blocker = "Header-only; verify individual component provenance before qualification; no emulator or proprietary inputs.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    kova-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:kova-pl/kova/e0cf60a8e42f75fb9dc2382da387735837fd710d";
      provenance = "Minimal Darwin libSystem table and cross toolchain SDK packaging.";
      target = "macOS ARM64";
      enabled = false;
      blocker = "Source origin of the stub not established; audit source recipe and license without fetching toolchain binary or SDK stub.";
      research = { scope = "component-audit"; family = "kova"; };
    };
    mine-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:gfyrgu/Mine/eceacd8d641843663b61b11add8381bb371c15b3";
      provenance = "Mine provides its own MIT SDK headers and source-built Mach-O compatibility libraries; upstream explicitly excludes proprietary macOS sysroots.";
      target = "Darwin x86_64 and ARM64";
      enabled = false;
      blocker = "Header probe first; upstream full runtime assembly has a large source dependency closure.";
      research = { scope = "header-control"; family = "mine"; };
    };
    bitten-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:GhouI/bitten/62fe4bcfb8221e8ff9bb89931573b4ccd724fe3e";
      provenance = "MIT independent Linux Mach-O runtime, SDK headers and upstream gen-tbd recipe based on its own runtime exports.";
      target = "Darwin x86_64";
      enabled = false;
      blocker = "Build original Linux runtime solely to list its exports and generate stub; test unchanged C source; retarget macOS declaration separately.";
      research = { scope = "sdk-assembly"; family = "bitten"; };
    };
    apple-oss-xnu = {
      application = { scope = "research-only"; targets = []; };
      source = "github:apple-oss-distributions/xnu/f6217f891ac0bb64f3d375211650a4c1ff8ca1ea";
      provenance = "Apple public source distribution, APSL and individual component licenses; XNU header dependency of many SDKs.";
      target = "Darwin kernel public headers";
      enabled = false;
      blocker = "Standalone header component control, not an assembled SDK; do not use host libc or Xcode.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    darling-libc = {
      application = { scope = "research-only"; targets = []; };
      source = "github:darlinghq/darling-libc/3a67b1150c3c61dc1c9a121e022501020ca0a2ab";
      provenance = "Standalone Darling fork of Apple public Libc, APSL and component licenses; original unistd header inspected.";
      target = "Darwin C library";
      enabled = false;
      blocker = "Raw headers require other Darling and XNU components; no fallback SDK. Same Darwin/Darling ancestry.";
      research = { scope = "header-control"; family = "darling"; };
    };
    vibedarling = {
      application = { scope = "research-only"; targets = []; };
      source = "github:deepai-org/vibedarling-darling/accee8af7b35e4fd0af6736e5f2f27456d8071d0";
      provenance = "Darling fork with public APSL TargetConditionals and GPL repository license.";
      target = "Darwin SDK headers";
      enabled = false;
      blocker = "Shared Darling lineage; compare preprocessor platform declarations independently, no submodule or proprietary SDK downloads.";
      research = { scope = "header-control"; family = "darling"; };
    };
    darling-cocotron = {
      application = { scope = "research-only"; targets = []; };
      source = "github:darlinghq/darling-cocotron/f255831ac250d6ced32478514d70b93ee92404f7";
      provenance = "Cocotron independent framework implementation used by Darling; inspected MIT-licensed CGGeometry header.";
      target = "CoreGraphics framework";
      enabled = false;
      blocker = "Framework header probe only; may need CoreFoundation dependency from same SDK family.";
      research = { scope = "framework-control"; family = "darling"; };
    };
    apple-oss-libplatform = {
      application = { scope = "research-only"; targets = []; };
      source = "github:apple-oss-distributions/libplatform/2512ffd8bb5c6caff3c8ea83331ab8a0adc820c3";
      provenance = "Apple open-source libplatform, Apache-2.0 os/lock.h and other public component sources.";
      target = "Darwin platform library";
      enabled = false;
      blocker = "Header probe for os_unfair_lock; not full SDK, dependencies intentionally reported.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    rocosmo-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:pmarreck/rocosmo/a7e3eb5d1bc79114fc52702868e07bf80147c708";
      provenance = "MIT project; explicitly minimal upstream libSystem stub containing exit, mmap, write and dyld binder.";
      target = "Darwin x86_64 and ARM64";
      enabled = false;
      blocker = "Fixed negative linker control; no missing symbols added.";
      research = { scope = "linker-control"; family = "rocosmo"; };
    };
    wintosh-darwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:tarekwasfy01/Wintosh/eaeecf1f550a45cf88e936c02ca4501a64f21a9c";
      provenance = "Upstream test fixture explicitly declares original, not copied Apple SDK manifest; Wintosh-original MIT license.";
      target = "Darwin x86_64";
      enabled = false;
      blocker = "Only the original fixture is fetched; legacy TBD syntax and limited exports; no Windows runtime execution.";
      research = { scope = "linker-control"; family = "wintosh"; };
    };
    apple-oss-libpthread = {
      application = { scope = "research-only"; targets = []; };
      source = "github:apple-oss-distributions/libpthread/42d026df5b07825070f60134b980a1ec2552dfee";
      provenance = "Apple public libpthread source; pthread/pthread.h includes APSL and OSF notices.";
      target = "Darwin POSIX threading headers";
      enabled = false;
      blocker = "Independent header dependency probe, not a complete SDK.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    poopterm-tcc = {
      application = { scope = "research-only"; targets = []; };
      source = "github:poopware-laboratories/poopterm/b828165735586d3c001e1776923f77351aa26f1a";
      provenance = "AGPL-3.0 iOS terminal project with a self-contained TCC header tree; original Darwin types and POSIX sleep/write declarations inspected.";
      target = "ARM64 iOS";
      enabled = false;
      blocker = "Header-only compilation; do not run iOS terminal or its compiler. No standalone linker library established.";
      research = { scope = "header-control"; family = "poopterm"; };
    };
    darwinator = {
      application = { scope = "research-only"; targets = []; };
      source = "github:pearOS-bsd/darwinator/540c26b6cac2b3592ee20218afb938ff39cf1806";
      provenance = "BSD-2-Clause project, fixed Mach-O timer test libSystem stub includes write, sleep, dispatch and XPC symbols.";
      target = "x86_64 Darwin";
      enabled = false;
      blocker = "Retargeted linker-only fixture; no runtime execution and no application-derived symbol additions.";
      research = { scope = "linker-control"; family = "darwinator"; };
    };
    xnuwin = {
      application = { scope = "research-only"; targets = []; };
      source = "github:xnuwin/xnuwin/338a62d9fc5d6d0d139317a98d0e22c1fe617244";
      provenance = "MIT project with explicitly SDK-free libSystem link-time stand-in for existing upstream tests.";
      target = "x86_64 Darwin";
      enabled = false;
      blocker = "Fixed upstream export subset; linker-only diagnostic, not independent C SDK or runtime qualification.";
      research = { scope = "linker-control"; family = "xnuwin"; };
    };
    apple-oss-libmalloc = {
      application = { scope = "research-only"; targets = []; };
      source = "github:apple-oss-distributions/libmalloc/c49dafa25f1efe8607701ae6014a663ad2ee437f";
      provenance = "Apple public libmalloc source; inspected APSL malloc/malloc.h.";
      target = "Darwin allocation ABI";
      enabled = false;
      blocker = "Component header test only; dependencies on other public Darwin header components reported.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    apple-oss-libdispatch = {
      application = { scope = "research-only"; targets = []; };
      source = "github:apple-oss-distributions/libdispatch/2361ffb78a76f7ee488cd052eb0bc5c767118bf9";
      provenance = "Public Apple libdispatch source; Apache-2.0 public dispatch headers.";
      target = "Darwin dispatch ABI";
      enabled = false;
      blocker = "Component header test only; no proprietary SDK or host libc fallback.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    swift-corelibs-dispatch = {
      application = { scope = "research-only"; targets = []; };
      source = "github:swiftlang/swift-corelibs-libdispatch/20b4c8b2e168a20a661edf8ce9c2bcc6dc79793b";
      provenance = "Open Swift corelibs dispatch fork, Apache-2.0; distinct revision of the same dispatch family.";
      target = "Cross-platform dispatch ABI";
      enabled = false;
      blocker = "Compare Darwin-mode headers independently; not a standalone C SDK.";
      research = { scope = "header-control"; family = "apple-oss"; };
    };
    pinball-mini = {
      application = { scope = "policy-blocked"; targets = [ "device-arm64" ]; reason = "No verified root licence."; };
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
  # Separate controls: don't count macOS or compile-only results as iOS apps.
  additionalMatrix = {
    include = builtins.concatLists (map (sdk:
      map (replica: { inherit sdk replica; scope = candidates.${sdk}.additionalProbe; }) [ 1 2 ]
    ) (builtins.filter (sdk: candidates.${sdk} ? additionalProbe) (builtins.attrNames candidates)));
  };
  iosModuleMatrix = {
    include = builtins.concatLists (map (sdk:
      map (replica: { inherit sdk replica; scope = candidates.${sdk}.iosModuleProbe; }) [ 1 2 ]
    ) (builtins.filter (sdk: candidates.${sdk} ? iosModuleProbe) (builtins.attrNames candidates)));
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
