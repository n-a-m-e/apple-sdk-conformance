let
  direct = {
    kind = "direct"; products = [ "main.o" "executable" ];
    inherit ((import ../minimal-build-profiles.nix).handmade) metadataFlags;
  };
  objc = direct // { products = direct.products ++ [ "payload.tar" ]; flags = [ "-fobjc-arc" ];
    targets = [ "simulator" "simulator-arm64" "device" ];
  };
  resourceRoot = "test/starlark_tests/resources";
  bazel = objc // {
    sourceKey = "bazel"; file = resourceRoot + "/main.m";
    plist = resourceRoot + "/Info.plist"; leaf = "bazel-minimal";
    linkFlags = [ "-framework" "Foundation" "-lobjc" ];
    plistTool = "tools/plisttool/plisttool.py"; resources = [];
  };
  increment = parent: from: to: parent // {
    resources = parent.resources ++ [{ source = resourceRoot + "/" + from; destination = to; }];
  };
  french = increment bazel "fr.lproj/localized.strings" "fr.lproj/localized.strings";
  settings = increment bazel "settings_ios.bundle/Root.plist" "Settings.bundle/Root.plist";
  # Original upstream projects and workspaces, not generated projects.
  isimProject = {
    kind = "xcode-project"; products = [ "executable" "payload.tar" ];
    sourceKey = "isim";
    configuration = "Release";
    builderPackage = "isim-distribution";
    targets = [ "simulator" ]; allowedSdks = [ "isim" "apple" ];
    compilerExecutables = [ "clang" ];
    linkerExecutables = [ "ld64.lld" "ld" ];
    minimumLinuxLLVM = "21";
  };
  handmade = direct // { products = direct.products ++ [ "payload.tar" ]; inherit ((import ../minimal-build-profiles.nix).handmade) flags; sourceKey = "handmade"; file = "main.c"; plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios"; };
  zigC = direct // { flags = [ "-O0" "-g0" ]; leaf = "zig-c";
    sourceKey = "zig-fixtures";
    file = "test/standalone/c_compiler/test.c";
  };
  # Build original upstream samples and fixtures via their existing Xcode projects.
  swiftProject = directory: name: isimProject // {
    leaf = name; directory = "isim/" + directory + "/" + name;
    container = name + ".xcodeproj"; scheme = name; swiftPackage = "swift-624";
  };
  isimSample = swiftProject "samples";
  pods = isimProject // {
    leaf = "App"; directory = "isim/tests/fixtures/PodsApp";
    container = "App.xcworkspace"; scheme = "App";
  };
in {
  isim-pods = pods;
  isim-pods-debug = pods // { configuration = "Debug"; };
  # Focused only until the pinned source-built Swift compiler is qualified.
  isim-build-phases = swiftProject "tests/fixtures" "BuildPhases";
  isim-absent-framework = swiftProject "tests/fixtures" "AbsentFramework";
  isim-asset-symbols = isimSample "HelloAssetSymbols";
  isim-storyboards = isimSample "HelloStoryboards";
  isim-core-data = isimSample "HelloCoreData";
  isim-core-ml = isimSample "HelloCoreMLModels";
  isim-custom-intents = isimSample "HelloCustomIntents";
  minimal = { inherit (direct) kind products; flags = []; leaf = "minimal";
    files = { device = "tests/minimal-arm64.s"; simulator = "tests/minimal-x86_64.s";
      simulator-arm64 = "tests/minimal-arm64.s"; }; };
  minimal-c = direct // { flags = []; leaf = "minimal-c"; file = "tests/minimal.c"; metadataFlags = []; };
  zig-c = zigC;
  zig-c-embed = zigC // {
    leaf = "zig-c-embed"; file = "test/standalone/c_embed_path/test.c";
    flags = zigC.flags ++ [ "-std=c23" ];
    embedDir = "test/standalone/c_embed_path/data";
  };
  bazel-minimal = bazel;
  handmade-uikit = objc // {
    sourceKey = "uikit"; file = "main.m";
    plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios";
    linkFlags = [ "-framework" "UIKit" "-lobjc" ];
  };
  raw-resource = increment bazel "Another.plist" "Another.plist";
  localized-fr = french;
  localized-it = increment french "it.lproj/localized.strings" "it.lproj/localized.strings";
  settings-root = settings;
  settings-localized = increment settings "settings_ios.bundle/Base.lproj/Root.strings" "Settings.bundle/Base.lproj/Root.strings";
} // builtins.mapAttrs (_: mode: handmade // {
  flags = map (flag: if flag == "-O0" then mode else flag) handmade.flags;
}) (import ../minimal-build-profiles.nix).handmadeOptimisations
