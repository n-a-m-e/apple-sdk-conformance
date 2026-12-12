let
  sources = import ./sources.nix;
  nativeObjc = {
    kind = "objc"; bundle = true; flags = [ "-fobjc-arc" ];
    targets = [ "simulator" ]; allowedHosts = [ "macos" ]; allowedLinkers = [ "apple-modern" ];

  };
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
in {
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
