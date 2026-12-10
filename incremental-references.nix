# Incremental capability registry. Each runnable variant inherits the entire parent
# payload and adds exactly one declared resource operation. No application sources
# or SDKs are stored here. Actual upstream Bazel targets remain distinct from
# controlled packaging adapters (which do not claim to exercise Bazel itself).
let
  minimal = import ./minimal-references.nix;
  bazel = minimal.refs.bazel-minimal.source;
  isim = "github:kolabs-dev/isim/a9d8a1b82ef570e925c3d950706c8e8447f59a91";
  resourceRoot = "test/starlark_tests/resources";
  variants = {
    raw-resource = {
      parent = "bazel-minimal";
      introduces = "one raw resource file";
      sourcePath = "${resourceRoot}/Another.plist";
      destination = "Another.plist";
      upstreamTarget = "example_filegroup";
    };
    localized-fr = {
      parent = "bazel-minimal";
      introduces = "one localized raw string table";
      sourcePath = "${resourceRoot}/fr.lproj/localized.strings";
      destination = "fr.lproj/localized.strings";
      upstreamTarget = "app_with_fr_and_it_localized_strings";
    };
    localized-it = {
      parent = "localized-fr";
      introduces = "one additional localization";
      sourcePath = "${resourceRoot}/it.lproj/localized.strings";
      destination = "it.lproj/localized.strings";
      upstreamTarget = "app_with_fr_and_it_localized_strings";
    };
    settings-root = {
      parent = "bazel-minimal";
      introduces = "Settings.bundle container and root preferences";
      sourcePath = "${resourceRoot}/settings_ios.bundle/Root.plist";
      destination = "Settings.bundle/Root.plist";
      upstreamTarget = "app_with_settings_bundle_only";
    };
    settings-localized = {
      parent = "settings-root";
      introduces = "localized settings strings";
      sourcePath = "${resourceRoot}/settings_ios.bundle/Base.lproj/Root.strings";
      destination = "Settings.bundle/Base.lproj/Root.strings";
      upstreamTarget = "app_with_settings_bundle_only";
    };
  };
  order = [ "raw-resource" "localized-fr" "localized-it" "settings-root" "settings-localized" ];
in
assert builtins.all (id: builtins.elem variants.${id}.parent ([ "bazel-minimal" ] ++ order)) order;
{
  inherit bazel isim variants order;
  baseline = {
    run = 48500425371;
    reference = "bazel-minimal";
    target = minimal.target;
    routes = [ "open-linux" "open-mac" ];
  };
  # Existing upstream samples are research candidates only. Multiple simultaneous
  # differences must be decomposed before a single-capability claim.
  candidates = {
    hello-counter = {
      parent = "handmade-uikit";
      introduces = "UIKit interaction";
      source = isim;
      path = "isim/samples/HelloCounter/HelloCounter";
      runtimeTest = "isim/tests/ui/test_hellocounter.py";
      scope = "multi-feature-candidate";
      incidentalChanges = [ "scene lifecycle" "multiple source files" "button configuration" "stack layout" "appearance switch" "fonts" ];
    };
    hello-counter-swift = {
      parent = "hello-counter";
      introduces = "Swift UIKit implementation";
      source = isim;
      path = "isim/samples/HelloCounterSwift/HelloCounterSwift";
      runtimeTest = "isim/tests/ui/test_hellocounter_swift.py";
      scope = "paired-source-audit-required";
    };
  };
}
