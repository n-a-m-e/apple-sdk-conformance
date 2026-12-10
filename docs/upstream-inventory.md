# Upstream reference inventory

The [registry](../upstream-inventory.nix) pins 24 source revisions. The [workflow](../.github/workflows/upstream-inventory.yml) enumerates every tracked path inside declared roots, lists build manifests and extracts declaration lines without running upstream code. These are not evaluated build graphs. Missing roots and failures remain visible. Dynamic target names and generated tasks require native tool evaluation after provenance review.

Select targets by exact upstream label/scheme/product/task, parent, source/dependency/resource delta, runtime test, licence and SDK requirements. Prefer a single independently audited capability change; keep component, negative, application and integration tests distinct. Use native Bazel query/cquery, xcodebuild -list -json, Tuist generated project inspection, SwiftPM dump-package/describe, Gradle projects/tasks, CMake File API and lit --show-tests for evaluation. Existing Handmade C priority and full-payload qualification rules remain unchanged. No application builds are scheduled.

Apple Scrumdinger and Landmarks are tutorial archive sources, not Git revisions. Pin archive URLs and SHA-256 and review licences before inventorying Xcode schemes. The older Landmarks tutorial is distinct from the newer Liquid Glass sample. The canonical Kotlin networking tutorial repository is kotlin-hands-on/kmp-networking-and-data-storage. KMP Template alternate Kotlin Toolchain branch still needs a separate pinned revision and delta audit.

## Initial direct API observations

[Initial literal inventory](upstream-inventory-initial.json) records immutable revisions, source paths, blob IDs and line numbers for four Bazel manifests, plus 12 upstream directory listings. This is historical discovery evidence, not a manually maintained compatibility matrix. A literal name declaration is not necessarily an evaluated target: conditional rules, macro expansions, test-only targets, and deliberately invalid fixtures remain separate.

## First audited parent/child candidates

The following pairs were inspected in the pinned rules_apple and rules_ios manifests. Their top-level declarations establish the shared inputs; dependency closure and generated artifacts still need native evaluation. No pair is promoted to a runnable conformance lane by this inventory.

| Parent | Child | Observed declared delta |
| --- | --- | --- |
| rules_apple `//test/starlark_tests/targets_under_test/ios:app_minimal` | `app_with_settings_bundle_only` | Adds settings_bundle; same objc_main_lib, Info.plist, bundle id, family, minimum OS and provisioning setting |
| rules_apple `app_minimal` | `app_with_fr_and_it_localized_strings` | Adds two localized string resources; same main library, plist and application settings; two resource files, not one |
| rules_apple `app_minimal` | `app_multiple_infoplists` | Adds Another.plist but removes explicit provisioning_profile; not a strict single-variable pair until unsigned route is audited |
| rules_ios `//tests/ios/app:FW` | `FW2` | Adds a framework dependency on FW, but uses a different source directory; component comparison, not strict parent-child app |
| rules_ios `//tests/ios/app:AppTestOnly` | `AppTestOnlyWithExtension` | Same AppTestOnly/App.swift, library dependencies and other declared app attributes; adds ExampleExtensionWithTestOnly |
| rules_ios `AppWithResources` | `AppWithSettings` | Same App/main.m and framework dependencies; swaps XIB for settings bundle; sibling comparison, not a cumulative increment |
| rules_ios `App` | `AppWithExtension` | Both already embed an extension; FW2 removed in child; framework-dependency delta, not extension introduction |

Inspect the original [rules_apple BUILD](https://github.com/bazelbuild/rules_apple/blob/22c1f07e15300a04d593d6d17ee9f2791c172dd9/test/starlark_tests/targets_under_test/ios/BUILD) and [rules_ios BUILD](https://github.com/bazel-ios/rules_ios/blob/0a0d0f886e90fe647047b18e664c67d99577ce06/tests/ios/app/BUILD.bazel). Different target names can change generated product names or plist metadata even when explicit attributes otherwise match; audit these differences, never normalize outputs to manufacture equality.
