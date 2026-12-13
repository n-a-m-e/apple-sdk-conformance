# Canonical minimal cross-host profile. Explicit SDK metadata alignment is
# a separate diagnostic; native cross-host builds retain their SDK metadata.
{
  # One source of truth for Handmade optimisation variants and their selections.
  handmadeOptimisations = {
    handmade = "-O0"; handmade-o1 = "-O1"; handmade-o2 = "-O2";
    handmade-o3 = "-O3"; handmade-os = "-Os"; handmade-oz = "-Oz";
  };
  handmade = rec {
    flags = [ "-O0" "-g0" "-fstack-protector-strong" ];
    sdkVersion = (import ./xcode-policy.nix).iosSDKVersion;
    deploymentVersion = "17.0";
    targets = {
      device = "arm64-apple-ios${deploymentVersion}";
      simulator = "x86_64-apple-ios${deploymentVersion}-simulator";
      simulator-arm64 = "arm64-apple-ios${deploymentVersion}-simulator";
    };
    metadataFlags = [ "-Xclang" "-target-sdk-version=${sdkVersion}" ];
  };
}
