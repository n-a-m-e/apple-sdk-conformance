# Canonical minimal cross-host profile. Explicit SDK metadata alignment is
# a separate diagnostic; native cross-host builds retain their SDK metadata.
{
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
