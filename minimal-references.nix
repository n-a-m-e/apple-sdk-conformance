# Smallest upstream simulator applications first. No sources are vendored.
# Direct compiler invocation is needed to keep flags and bundle packaging
# identical across the official and open toolchain experiments.
let
  refs = {
    handmade-c = {
      name = "Handmade iOS (C)";
      source = "github:tommylau-exe/handmade-ios/b2d74e0841616519748ac29b13c789d5aaa94e10";
      license = "MIT";
      file = "main.c";
      plist = "handmade-ios.app/Info.plist";
      executable = "handmade-ios";
      flags = [];
      template = false;
      scope = "launchable-exiting-app";
    };
    bazel-minimal = {
      name = "Bazel minimal application fixture";
      source = "github:bazelbuild/rules_apple/22c1f07e15300a04d593d6d17ee9f2791c172dd9";
      license = "Apache-2.0";
      file = "test/starlark_tests/resources/main.m";
      plist = "test/starlark_tests/resources/Info.plist";
      executable = "bazel-minimal";
      flags = [ "-fobjc-arc" "-framework" "Foundation" ];
      template = true;
      scope = "packaging-fixture";
    };
    handmade-uikit = {
      name = "Handmade iOS (UIKit)";
      source = "github:tommylau-exe/handmade-ios/7b086608f9aa0e2e953c7da7c341267e24fc662c";
      license = "MIT";
      file = "main.m";
      plist = "handmade-ios.app/Info.plist";
      executable = "handmade-ios";
      flags = [ "-fobjc-arc" "-framework" "UIKit" ];
      template = false;
      scope = "interactive-app";
    };
  };
  order = [ "handmade-c" "bazel-minimal" "handmade-uikit" ];
  routes = [
    { route = "open-linux"; os = "ubuntu-24.04"; }
    { route = "open-mac"; os = "macos-26"; }
    { route = "apple-mac"; os = "macos-26"; }
  ];
in {
  inherit refs order routes;
  target = (import ./minimal-build-profiles.nix).handmade.targets.simulator;
  matrix.include = builtins.concatLists (map (route:
    map (replica: route // { inherit replica; }) [ 1 2 ]
  ) routes);
}
