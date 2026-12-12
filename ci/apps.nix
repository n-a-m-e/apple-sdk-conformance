let
  sources = import ./sources.nix;
  nativeObjc = {
    kind = "objc"; bundle = true; flags = [ "-fobjc-arc" ];
    targets = [ "simulator" ]; allowedHosts = [ "macos" ]; allowedLinkers = [ "apple-modern" ];

  };
  isimSource = (builtins.fromJSON (builtins.readFile ./official-sources.json)).isim;
  resourceRoot = "test/starlark_tests/resources";
  bazel = nativeObjc // {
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
    sourceKey = "isim-project";
    source = "github:${isimSource.owner}/${isimSource.repo}/${isimSource.rev}";
    sourceNarHash = isimSource.narHash;
    configuration = "Release";
    targets = [ "simulator" ]; allowedSdks = [ "isim" "apple" ];
    allowedCompilers = [ "llvm22-clang" "apple-clang" ];
    allowedLinkers = [ "llvm22-upstream" "apple-modern" ];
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
  minimal = { kind = "asm"; bundle = false; flags = []; leaf = "minimal"; };
  handmade = { kind = "c"; bundle = true; inherit ((import ../minimal-build-profiles.nix).handmade) flags; sourceKey = "handmade"; source = sources.handmade; file = "main.c"; bundleName = "handmade-ios.app"; plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios"; };
  bazel-minimal = bazel;
  handmade-uikit = nativeObjc // {
    sourceKey = "uikit"; source = sources.uri "uikit"; file = "main.m";
    plist = "handmade-ios.app/Info.plist"; bundleName = "handmade-ios.app"; leaf = "handmade-ios";
    framework = "UIKit";
  };
  raw-resource = increment bazel "Another.plist" "Another.plist";
  localized-fr = french;
  localized-it = increment french "it.lproj/localized.strings" "it.lproj/localized.strings";
  settings-root = settings;
  settings-localized = increment settings "settings_ios.bundle/Base.lproj/Root.strings" "Settings.bundle/Base.lproj/Root.strings";
}
