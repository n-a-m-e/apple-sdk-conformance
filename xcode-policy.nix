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
    LD_DETERMINISTIC_MODE = "YES";
    LD_GENERATE_MAP_FILE = "YES";
  };
  # Separate profiles because these upstream flags change generated code.
  profiles = {
    controlled = settings;
    day-flags = settings // {
      OTHER_CFLAGS = "$(inherited) -fno-objc-msgsend-selector-stubs -ffile-prefix-map=/private/tmp/apple-sdk-conformance/reference=.";
      OTHER_SWIFT_FLAGS = "$(inherited) -Xcc -fno-objc-msgsend-selector-stubs -debug-prefix-map /private/tmp/apple-sdk-conformance/reference=.";
      OTHER_LDFLAGS = "$(inherited) -Wl,-oso_prefix,/private/tmp/apple-sdk-conformance/reference/ -Wl,-objc_stubs_small";
    };
    # Isolate the suspected objc_msgSend linker instability. No C/Swift
    # compilation flags are changed in this profile.
    people-objc-small = settings // {
      OTHER_LDFLAGS = "$(inherited) -Wl,-objc_stubs_small";
    };
    link-diagnostics = settings // {
      OTHER_LDFLAGS = "$(inherited) -Wl,-debug_snapshot";
    };
  };
  render = values: builtins.concatStringsSep "\n" (
    [ "// Generated from xcode-policy.nix; experimental unsigned device builds only." ]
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
  inherit settings environment profiles;
  configurations = builtins.mapAttrs (_: render) profiles;
  utilities = [ "git" "python3" "zip" "unzip" "gnutar" "coreutils" "findutils" "diffutils" "file" "libarchive" ];
  references = builtins.attrNames (import ./references.nix);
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
    nixpkgs = (import ./sdks.nix).nixpkgs;
    zuluKmp = "21.0.13+2";
    zuluPeople = "17.0.21+2";
    dayCli = "0.7.20";
    go = "1.27.0";
  };
  buildRoot = "/private/tmp/apple-sdk-conformance";
  umask = "022";
  xcconfig = render settings;
}
