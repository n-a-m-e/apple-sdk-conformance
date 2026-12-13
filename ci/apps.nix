let
  sources = import ./sources.nix;
  objc = {
    kind = "objc"; bundle = true; flags = [ "-fobjc-arc" ];
    targets = [ "simulator" "simulator-arm64" "device" ];
  };
  resourceRoot = "test/starlark_tests/resources";
  bazel = objc // {
    sourceKey = "bazel"; source = sources.uri "bazel"; file = resourceRoot + "/main.m";
    plist = resourceRoot + "/Info.plist"; bundleName = "bazel-minimal.app"; leaf = "bazel-minimal";
    framework = "Foundation";
    template = true; resources = [];
  };
  increment = parent: from: to: parent // {
    inherit (parent) source;
    resources = parent.resources ++ [{ source = resourceRoot + "/" + from; destination = to; }];
  };
  french = increment bazel "fr.lproj/localized.strings" "fr.lproj/localized.strings";
  settings = increment bazel "settings_ios.bundle/Root.plist" "Settings.bundle/Root.plist";
  # Original upstream projects and workspaces, not generated projects.
  isimProject = {
    kind = "xcode-project"; bundle = true;
    sourceKey = "isim";
    source = sources.uri "isim";
    sourceNarHash = sources.lock.git.isim.narHash;
    configuration = "Release";
    targets = [ "simulator" ]; allowedSdks = [ "isim" "apple" ];
    allowedCompilers = [ "llvm22-clang" "apple-clang" ];
    allowedLinkers = [ "llvm22-upstream" "apple-modern" ];
  };
  handmade = { kind = "c"; bundle = true; inherit ((import ../minimal-build-profiles.nix).handmade) flags; sourceKey = "handmade"; source = sources.handmade; file = "main.c"; bundleName = "handmade-ios.app"; plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios"; };
  zigC = { kind = "c"; bundle = false; flags = [ "-O0" "-g0" ]; leaf = "zig-c";
    sourceKey = "zig-fixtures"; source = sources.uri "zig-fixtures";
    file = "test/standalone/c_compiler/test.c";
  };
  # Build original upstream samples via their existing Xcode projects.
  isimSample = name: isimProject // {
    leaf = name; directory = "isim/samples/" + name;
    container = name + ".xcodeproj"; scheme = name; swift = true;
  };
  pods = isimProject // {
    leaf = "App"; directory = "isim/tests/fixtures/PodsApp";
    container = "App.xcworkspace"; scheme = "App";
    lockfiles = [ "Podfile.lock" "Pods/Manifest.lock" ];
  };
in {
  isim-pods = pods;
  isim-pods-debug = pods // { configuration = "Debug"; };
  # Focused only until the pinned source-built Swift compiler is qualified.
  isim-build-phases = isimProject // {
    leaf = "BuildPhases"; directory = "isim/tests/fixtures/BuildPhases";
    container = "BuildPhases.xcodeproj"; scheme = "BuildPhases"; swift = true;
  };
  isim-absent-framework = isimProject // {
    leaf = "AbsentFramework"; directory = "isim/tests/fixtures/AbsentFramework";
    container = "AbsentFramework.xcodeproj"; scheme = "AbsentFramework"; swift = true;
  };
  isim-asset-symbols = isimSample "HelloAssetSymbols";
  isim-storyboards = isimSample "HelloStoryboards";
  isim-core-data = isimSample "HelloCoreData";
  isim-core-ml = isimSample "HelloCoreMLModels";
  isim-custom-intents = isimSample "HelloCustomIntents";
  minimal = { kind = "asm"; bundle = false; flags = []; leaf = "minimal"; };
  inherit handmade;
  zig-c = zigC;
  zig-c-embed = zigC // {
    leaf = "zig-c-embed"; file = "test/standalone/c_embed_path/test.c";
    flags = zigC.flags ++ [ "-std=c23" ];
    embedDir = "test/standalone/c_embed_path/data";
  };
  bazel-minimal = bazel;
  handmade-uikit = objc // {
    sourceKey = "uikit"; source = sources.uri "uikit"; file = "main.m";
    plist = "handmade-ios.app/Info.plist"; bundleName = "handmade-ios.app"; leaf = "handmade-ios";
    framework = "UIKit";
  };
  raw-resource = increment bazel "Another.plist" "Another.plist";
  localized-fr = french;
  localized-it = increment french "it.lproj/localized.strings" "it.lproj/localized.strings";
  settings-root = settings;
  settings-localized = increment settings "settings_ios.bundle/Base.lproj/Root.strings" "Settings.bundle/Base.lproj/Root.strings";
} // builtins.listToAttrs (map (mode: {
  name = "handmade-" + builtins.replaceStrings [ "O" ] [ "o" ] mode;
  value = handmade // { flags = map (flag: if flag == "-O0" then "-" + mode else flag) handmade.flags; };
}) [ "O1" "O2" "O3" "Os" "Oz" ])
