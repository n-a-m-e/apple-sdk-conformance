# Component diagnostics are intentionally not complete independent SDK builds.
# All C probes use the same source/target/profile as Handmade C.
let
  candidates = (import ./sdks.nix).candidates;
  profile = (import ./minimal-build-profiles.nix).handmade;
  adapters = {
    morpheus = { mode = "headers"; paths = [ "darwin-libs/libmorpheussys/include/sdk" ]; };
    apple-oss-libc = { mode = "headers"; paths = [ "include" ]; };
    llvm-test-sdks = { mode = "linker"; paths = [ "lld/test/MachO/Inputs/iPhoneSimulator.sdk/usr/lib" ]; simulatorOnly = true; };
    silk-darwin = { mode = "silk-linker"; paths = [ "compiler/src/driver/DarwinLink.silk" ]; };
    anyfs-darwin = { mode = "framework"; paths = [ "scripts/macho/sdk-stubs" ]; };
    # Upstream fixed device stubs, not application-derived imports.
    vinix-ios = { mode = "stub-directory"; paths = [ "examples/ios-2048/sdk" ]; deviceOnly = true; };
    refract-ios = { mode = "stub-directory"; paths = [ "tools/ios-minimal-sdk/lib" ]; deviceOnly = true; };
    vphone-linux-sdk = { mode = "stub-directory"; paths = [ "tools/guestbench/nosdk" ]; deviceOnly = true; };
    kakehashi = { mode = "audit"; paths = [ "crates/kh-libsystem/Cargo.toml" "README.md" ]; };
    finch = { mode = "audit"; paths = [ "README.md" "userland" "LICENSE-MIT" "LICENSE-APACHE" ]; };
    asteros = { mode = "audit"; paths = [ "README.md" "LICENSE" ]; };
    burdettie-os = { mode = "audit"; paths = [ "README.md" "crates/libsystem-shims" "crates/objc-runtime" ]; };
    darwin-port = { mode = "audit"; paths = [ "README.md" "LICENSE" ]; };
    noai-darling = { mode = "audit"; paths = [ "README.md" "basic-headers" ]; };
    open-apple-macros = { mode = "audit"; paths = [ "README.md" "LICENSE.md" "Package.swift" ]; };
    # Evidence-only audits: do not execute unreviewed upstream builders or
    # download Apple SDKs; these are not counted as runnable SDK adapters.
    historical-nixpkgs-darwin = { mode = "audit"; paths = [ "pkgs/os-specific/darwin/apple-source-releases/Libc" "pkgs/os-specific/darwin/apple-source-releases/default.nix" "pkgs/os-specific/darwin/darwin-stubs/default.nix" ]; };
    darwinbuild = { mode = "audit"; paths = [ "plists" "README" "LICENSE.txt" ]; };
    minicompiler-darwin = { mode = "audit"; paths = [ "src/stubs.mc" "src/sysroot.mc" "LICENSE" ]; };
    darnix = { mode = "audit"; paths = [ "nix/default.nix" "flake.nix" "README.md" ]; };
    openosx = { mode = "audit"; paths = [ "README.md" ]; };
    rosemary = { mode = "audit"; paths = [ "README.md" "crates/darwin/src/syscall/xnu" ]; };
    librecompat = { mode = "audit"; paths = [ "README.md" "LICENSE" "install-include" ]; };
    rasmalai-darwin = { mode = "audit"; paths = [ "compiler/sysroot" "compiler/linker/tests/macho_link.rs" ]; };
    arcan-darwin = { mode = "audit"; paths = [ "src/platform/darwin/libc_darwin.zig" "COPYING" ]; };
    gnustep-libobjc2 = { mode = "audit"; paths = [ "objc" "ABIDoc" "COPYING" ]; };
    gnustep-base = { mode = "audit"; paths = [ "Headers/Foundation" "COPYING.LIB" ]; };
  };
  lanes = id: let a = adapters.${id}; in
    if a.mode == "audit" then [ { sdk = id; target = "none"; replica = 1; inherit (a) mode paths; inherit (candidates.${id}) source; } ]
    else builtins.concatLists (map (target: map (replica: {
      sdk = id; inherit target replica; inherit (a) mode paths; inherit (candidates.${id}) source;
    }) [ 1 2 ]) (if a.simulatorOnly or false then [ profile.targets.simulator ] else if a.deviceOnly or false then [ profile.targets.device ] else [ profile.targets.device profile.targets.simulator ]));
in {
  inherit adapters;
  matrix.include = builtins.concatLists (map lanes (builtins.attrNames adapters));
}
