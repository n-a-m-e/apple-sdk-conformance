let
  sources = import ./sources.nix;
  nativeObjc = {
    kind = "objc"; scope = "full"; bundle = true; flags = [ "-fobjc-arc" ];
    targets = [ "simulator" ]; allowedHosts = [ "macos" ]; allowedLinkers = [ "apple-modern" ];
    capabilities = [ "entry-point" "bundle" "objc" ];
  };
  resourceRoot = "test/starlark_tests/resources";
  bazel = nativeObjc // {
    parent = "handmade"; source = sources.uri "bazel"; file = resourceRoot + "/main.m";
    plist = resourceRoot + "/Info.plist"; bundleName = "bazel-minimal.app"; leaf = "bazel-minimal";
    framework = "Foundation"; capabilities = nativeObjc.capabilities ++ [ "foundation" ];
    template = true; resources = [];
  };
  increment = parent: name: from: to: parent // {
    inherit (parent) source;
    scope = "experimental"; parent = name;
    resources = parent.resources ++ [{ source = resourceRoot + "/" + from; destination = to; }];
  };
  french = increment bazel "bazel-minimal" "fr.lproj/localized.strings" "fr.lproj/localized.strings";
  settings = increment bazel "bazel-minimal" "settings_ios.bundle/Root.plist" "Settings.bundle/Root.plist";
in {
  minimal = { kind = "asm"; scope = "smoke"; bundle = false; flags = []; capabilities = [ "entry-point" ]; leaf = "minimal"; };
  handmade = { kind = "c"; scope = "smoke"; bundle = true; inherit ((import ../minimal-build-profiles.nix).handmade) flags; parent = "minimal"; capabilities = [ "system-calls" "stack-protector" "bundle" ]; source = sources.handmade; file = "main.c"; bundleName = "handmade-ios.app"; plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios"; };
  bazel-minimal = bazel;
  handmade-uikit = nativeObjc // {
    parent = "bazel-minimal"; source = sources.uri "uikit"; file = "main.m";
    plist = "handmade-ios.app/Info.plist"; bundleName = "handmade-ios.app"; leaf = "handmade-ios";
    framework = "UIKit"; capabilities = nativeObjc.capabilities ++ [ "uikit" ];
  };
  raw-resource = increment bazel "bazel-minimal" "Another.plist" "Another.plist";
  localized-fr = french;
  localized-it = increment french "localized-fr" "it.lproj/localized.strings" "it.lproj/localized.strings";
  settings-root = settings;
  settings-localized = increment settings "settings-root" "settings_ios.bundle/Base.lproj/Root.strings" "Settings.bundle/Base.lproj/Root.strings";
}
