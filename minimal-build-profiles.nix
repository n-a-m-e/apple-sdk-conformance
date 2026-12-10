# Canonical minimal cross-host profile. Explicit SDK metadata alignment is
# a separate diagnostic; native cross-host builds retain their SDK metadata.
rec {
  optimized = [ "-O2" "-g0" ];
  unoptimized-strong = [ "-O0" "-g0" "-fstack-protector-strong" ];
  unoptimized-all = [ "-O0" "-g0" "-fstack-protector-all" ];
  optimized-all = [ "-O2" "-g0" "-fstack-protector-all" ];
  handmade = rec {
    flags = unoptimized-strong;
    sdkVersion = "26.2";
    deploymentVersion = "17.0";
    targets = {
      device = "arm64-apple-ios${deploymentVersion}";
      simulator = "x86_64-apple-ios${deploymentVersion}-simulator";
    };
    metadataFlags = [ "-Xclang" "-target-sdk-version=${sdkVersion}" ];
    platformFlags = {
      device = [ "-Wl,-platform_version,ios,${deploymentVersion},${sdkVersion}" ];
      simulator = [ "-Wl,-platform_version,ios-simulator,${deploymentVersion},${sdkVersion}" ];
    };
    openLinkFlags = [ "-fuse-ld=lld" ];
    unsignedFlags = [ "-Wl,-no_adhoc_codesign" ];
    llvm = {
      clang = "llvmPackages_22.clang-unwrapped";
      lld = "llvmPackages_22.lld";
      llvm = "llvmPackages_22.llvm";
    };
    tarFlags = [ "--format=gnu" "--sort=name" "--mtime=@0" "--owner=0" "--group=0" "--numeric-owner" ];
  };
}
