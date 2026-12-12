let
  sources = import ./ci/sources.nix;
  pin = id: let p = sources.lock.git.${id}; in "github:${p.repo}/${p.rev}";
  control = assembly: {
    kind = "assembled"; scope = "full"; host = "linux"; stage = "retargeted";
    targets = [ "device" "simulator" ];
    capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ];
    allowedLinkers = [ "cctools" "llvm22" ];
    inherit assembly;
  };
in {
  nixpkgs = sources.nixpkgs;
  candidates = {
    apple = { kind = "installed"; scope = "smoke"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" "objc" "foundation" "uikit" ]; host = "macos"; targets = [ "device" "simulator" ]; stage = "original"; };
    minidarwin = {
      kind = "release"; scope = "smoke"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" "llvm-version-sweep" ]; host = "linux"; targets = [ "device" "simulator" ]; stage = "retargeted";
      assembly = { kind = "archive"; root = "find-unistd"; };
    } // sources.sdkReleases.minidarwin;
    isim = {
      kind = "release"; scope = "full"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "linux"; targets = [ "simulator" ]; stage = "original";
      assembly = { kind = "archive"; root = "isim-0.36.0-linux-x86_64/sdk"; };
    } // sources.sdkReleases.isim;
    ravynos = {
      kind = "release"; scope = "full"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "linux"; targets = [ "simulator" ]; stage = "retargeted";
      assembly = { kind = "archive"; root = "find-unistd"; };
    } // sources.sdkReleases.ravynos;
    # macOS-origin SDKs are diagnostic controls, not genuine iOS SDKs.
    scalino = control { kind = "scalino"; source = pin "scalino"; };
    puredarwin = control { kind = "upstream-package"; source = pin "puredarwin"; package = "toolchain.apple-sdk"; root = "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"; };
    zig-darwin-full = control { kind = "zig-darwin"; };
    tinygo-macos = (control { kind = "tinygo"; source = pin "tinygo"; }) // { alignmentSupported = false; };
  };
}
