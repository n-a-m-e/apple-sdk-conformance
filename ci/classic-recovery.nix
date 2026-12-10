# Reusable recovery cohorts; no duplicated SDK or toolchain definitions.
let
  reference = (import ./reference-evidence.nix).handmade-c;
  experiments = {
    zig-history = { packagedQualified = true; adapter = "research"; scope = "zig-history"; target = "arm64-apple-ios17.0"; prefix = "research"; tapi = false; historicalRun = "48614899740"; };
    scalino-arm = { packagedQualified = true; adapter = "retarget"; scope = "scalino-arm"; target = "arm64-apple-ios17.0"; prefix = "retarget"; tapi = false; historicalRun = "48620597505"; };
    ravynos = { packagedQualified = true; adapter = "retarget"; scope = "ravynos-recovery"; target = "x86_64-apple-ios17.0-simulator"; prefix = "retarget"; tapi = true; historicalRun = "48613802718"; };
    isim-device = { adapter = "minimal"; scope = "isim-device"; target = "arm64-apple-ios17.0"; prefix = "linux-minimal"; tapi = false; historicalRun = "48617186888"; };
  };
in { inherit experiments; ids = builtins.attrNames experiments; nativeRun = reference.native.run; openRun = reference.sharedOpen.run; }
