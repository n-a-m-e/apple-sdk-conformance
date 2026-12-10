# Declarative reproducibility inputs. Host provenance remains separate.
# See README: upstream Chromium, Native Aerials, Swift Build and rules_applecross.
let
  lock = builtins.fromJSON (builtins.readFile ./flake.lock);
  settings = {
    # Canonical previously verified Apple host metadata, not the actual runner.
    MAC_OS_X_PRODUCT_BUILD_VERSION = "25G332";
    MAC_OS_X_VERSION_ACTUAL = "260702";
    MAC_OS_X_VERSION_MAJOR = "260000";
    MAC_OS_X_VERSION_MINOR = "260700";
    # Chromium's target-specific macro must not change iOS deployment targets.
    "TARGET_MAC_OS_X_VERSION_MAJOR[sdk=macosx*]" = "260000";
    "ARCHS[sdk=iphoneos*]" = "arm64";
    ONLY_ACTIVE_ARCH = "NO";
    CODE_SIGNING_ALLOWED = "NO";
    CODE_SIGNING_REQUIRED = "NO";
    COMPILER_INDEX_STORE_ENABLE = "NO";
  };
  environment = {
    LANG = "C";
    LC_ALL = "C";
    TZ = "UTC";
    ZERO_AR_DATE = "1";
    PYTHONHASHSEED = "0";
    SWIFT_DETERMINISTIC_HASHING = "1";
    GIT_CONFIG_GLOBAL = "/dev/null";
    GIT_CONFIG_NOSYSTEM = "1";
    GRADLE_OPTS = "-Dorg.gradle.caching=false";
  };
in {
  inherit settings environment;
  references = builtins.attrNames lock.nodes.root.inputs;
  toolchain = {
    xcodePath = "/Applications/Xcode_26.3.app/Contents/Developer";
    xcodeVersion = "26.3";
    xcodeBuild = "17C529";
    iosSDKVersion = "26.2";
    iosSDKBuild = "23C57";
    nixpkgs = (import ./sdks.nix).nixpkgs;
    zuluKmp = "21.0.13+2";
    zuluPeople = "17.0.21+2";
    dayCli = "0.7.20";
    go = "1.27.0";
  };
  buildRoot = "/private/tmp/apple-sdk-conformance";
  umask = "022";
  xcconfig = builtins.concatStringsSep "\n" (
    [ "// Generated from xcode-policy.nix; experimental unsigned device builds only." ]
    ++ map (key: "${key} = ${settings.${key}}") (builtins.attrNames settings)
    ++ [ "" ]
  );
}
