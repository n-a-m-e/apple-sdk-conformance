# Declarative reproducibility inputs. Host provenance remains separate.
# See README: upstream Chromium, Native Aerials, Swift Build and rules_applecross.
let
  settings = {
    # Explicit build metadata policy, distinct from actual host provenance.
    # Chromium's target-specific macro must not change iOS deployment targets.
    "ARCHS[sdk=iphoneos*]" = "arm64";
    ONLY_ACTIVE_ARCH = "NO";
    CODE_SIGNING_ALLOWED = "NO";
    CODE_SIGNING_REQUIRED = "NO";
    COMPILER_INDEX_STORE_ENABLE = "NO";
    LD_DETERMINISTIC_MODE = "YES";
  };
  render = values: builtins.concatStringsSep "\n" (
    [ "// Unsigned device build settings." ]
    ++ map (key: "${key} = ${values.${key}}") (builtins.attrNames values)
    ++ [ "" ]
  );
  environment = {
    LANG = "C";
    LC_ALL = "C";
    TZ = "UTC";
    ZERO_AR_DATE = "1";
    PYTHONHASHSEED = "0";
    SWIFT_DETERMINISTIC_HASHING = "1";
    GIT_CONFIG_GLOBAL = "/private/tmp/apple-sdk-conformance/gitconfig";
    GIT_CONFIG_NOSYSTEM = "1";
    GRADLE_OPTS = "-Dorg.gradle.caching=false";
  };
in {
  inherit settings environment;
  dayToolchain = {
    xcodePath = "/Applications/Xcode_27.app/Contents/Developer";
    xcodeVersion = "27.0";
    xcodeBuild = "27A266a";
    iosSDKVersion = "27.0";
    # Record the actual SDK build and compare between replicas; exact Xcode build pinned.
  };
  toolchain = {
    xcodePath = "/Applications/Xcode_26.3.app/Contents/Developer";
    xcodeVersion = "26.3";
    xcodeBuild = "17C529";
    iosSDKVersion = "26.2";
    iosSDKBuild = "23C57";
    zuluKmp = "21.0.13+2";
    zuluPeople = "17.0.21+2";
    dayCli = "0.7.20";
  };
  buildRoot = "/private/tmp/apple-sdk-conformance";
  umask = "022";
  xcconfig = render settings;
}
