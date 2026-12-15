# Experiments

The [repository policy](../POLICY.md) applies to every experiment. This guide describes the current selection and evidence contracts; the [design](design.md) explains the implementation. Neither registration nor structural checks establish successful compilation, reproducibility or Apple byte parity.

## Select an experiment

Routine scopes `smoke`, `full` and `experimental` select cumulative, explicitly bounded scenarios in [ci/scenarios.nix](../ci/scenarios.nix). On an approved `experiment/<topic>` branch, declare only the intended experiment in `experiment.nix` and select `focused`. For a named scenario, a minimal definition is:

```nix
{
  name = "framework-release-comparison";
  hypothesis = "Compare framework payloads across matched LLVM releases";
  scenarios = [ "framework-llvm-versions" ];
}
```

Choose named scenarios, application groups, exact cases or native regression requests as needed. [experiment.example.nix](../experiment.example.nix) is a complete native-layout ablation, not an empty template: copying it unchanged and adding a scenario also selects all of its ablation cases and isolation comparisons. No CI activation, dispatch or lock regeneration without explicit approval.

The actual scenario and component catalogs are authoritative. Do not copy their version lists, target inventories or case counts into this guide. Single-release generic controls use the newest eligible pins in [ci/sources.nix](../ci/sources.nix); cross-release sweeps derive their release inventories from the catalog. Historical reproduction controls retain their original explicit inputs, whereas the native-layout ablation now intentionally sweeps the pinned LLVM catalog. Broad sweeps stay focused.

### Explicit focused matrices

Each application group declares nonempty lists of `apps`, `hosts`, `targets`, `sdks`, `compilers` and `linkers`. Exact cases declare the corresponding singular fields. For example, an intentionally fixed comparison:

```nix
applications = [{
  apps = [ "handmade" ];
  hosts = [ "linux" ];
  targets = [ "device" "simulator" ];
  sdks = [ "minidarwin-21" "isim" ];
  compilers = [ "llvm21-clang" "llvm22-clang" ];
  linkers = [ "llvm22-upstream" ];
}];
```

The planner combines selections, deduplicates identical cases and records structurally unsupported requests with reasons in `excluded`. Known fixture, target, host and compiler ISA restrictions are structural. Missing SDK functionality that causes a native configure, compile, link or build command to reject established inputs is a measured failure; an SDK assembly, tool resolution, setup or evidence-collection failure is unavailable, not a measured compiler rejection. Eligible cases automatically receive an official Apple reference, with the selected modern/classic linker baseline. If that reference is structurally incompatible, the candidate is excluded with a reference-prefixed reason. Do not request duplicate native references or use packaged macOS tools as official references. Native SDK and tool selection follows the resolved target and `xcode-policy.json`: the Xcode version/build, iOS SDK version and device SDK build are pinned, while the simulator SDK build is currently recorded and required to be nonempty, not pinned. Compare actual retained SDK build identities when interpreting replica differences; never infer a simulator build identifier from the device SDK. Native project products additionally require the original Xcode settings record; the worker checks its live derived-data location, while the verifier checks the retained selection. A source inspection or mocked collection test is not an executed native reference build.

For coverage, distinguish registered component definitions, unique requested combinations, structural exclusions, resolved fresh application/reference cases, native regression cases and directed relink requests. These are different inventories, not interchangeable counts. Use `ci/check-plan.nix` to check exact selections and reference edges, resolved fixture and SDK definitions, direct-build metadata, required product inventories and pinned native regression inputs. Check exclusion reasons against the intended eligibility contract; an inventory match alone does not establish that every exclusion is justified. Negative checks should change a resolved definition while preserving its case identity, not merely delete a case. Registration and structural validation do not establish a measured result. Count prepared SDKs as variants of their original input, not as additional independent public SDKs. Do not infer that every target or feature works from a successful subset.

Use ordinary Nix attribute merges under `components = base: { ... };` for focused variants of SDKs, compilers, linkers and application fixtures. New identities must not collide with the catalog. Named scenarios resolve their selections from the base catalogs; explicitly select additional experiment components using groups or exact cases rather than assuming a named sweep includes them. Fixture additions use locked source-only inputs and the existing direct, project or compiler-suite route. Tool definitions declare their actual compile/link argv, native interface and ordered patches. Never infer behaviour from an identity suffix. No new builder or permanent alias for a one-off experiment is needed.

## Focused scenario guide

| Comparison | Scenario names |
| --- | --- |
| Public SDK and framework coverage | `sdk-comparison`, `framework-headers`, `framework-llvm-versions`, `framework-linkers`, `open-darwin-sdks`, `minidarwin-releases`, `zig-sdks`, `llvm-sdk-fixture` |
| Compiler and linker variation | `alternative-compilers`, `alternative-linkers`, `zig-compilers`, `zig-native-toolchains`, `zig-embed`, `optimisation`, `mold-comparison` |
| Original projects and application suites | `isim-samples`, `isim-fixtures`, `isim-project-sdks`, `llvm-test-suite`, `llvm-lto-versions`, `bundle-resources` |
| Upstream native regression tests | `macho-discovery`, `macho-cross-discovery`, `llvm-mc-versions`, `llvm-macho-inspection`, `llvm-codegen-versions`, `clang-regression-versions`, `clang-cross-discovery` |
| Fresh component controls and relink diagnostics | `apple-linker-controls`, `component-isolation`, `shared-object-linking`, `llvm-patch-differences`, `sdk-stub-differences` |
| Explicit historical metadata compatibility | `mold-metadata-compatibility`, `mold-metadata-relink` |

The generic `sdk-comparison` and `framework-headers` selections cover every original Linux-capable SDK on its declared targets, without redundant structurally unsupported requests. Explicit matrices still record structural exclusions. SDK controls include incomplete public header/stub trees and macOS-origin sysroots, not just full iOS SDK candidates. The LLVM synthetic SDK is a negative control. Prepared MiniDarwin variants are explicit controls, not independent SDKs. Refer to the [source provenance audit](design.md#sdk-source-provenance-source-inspection-not-archive-certification).

The focused `framework-llvm-versions` scenario uses the existing Foundation and UIKit fixtures with matched ordinary upstream Clang/LLD releases on the newest original MiniDarwin and Scalino iOS SDKs. It covers their declared targets and compares original objects, executables and unsigned payloads with official Apple references. Unsupported framework headers or linking remain measured outcomes. The routine framework selections stay unchanged.

The focused `framework-linkers` scenario holds the baseline Clang and the original Foundation and UIKit fixtures fixed on MiniDarwin and Scalino iOS. It compares the three baseline-release LLD variants and every ordinary alternative exposing the direct Darwin linker interface, for all declared SDK targets. These inputs exercise framework lookup and Objective-C linkage beyond the basic C/assembly linker sweep. Each candidate receives its designated native Apple linker reference (including classic where declared). Unsupported framework linking is a measured rejection; metadata-emulating variants are excluded, and the scope does not add routine jobs.

The focused `zig-native-toolchains` scenario compares each pinned Zig C compiler with its same-release native linker and the ordinary baseline LLD on MiniDarwin and Scalino iOS, for every declared target and the minimal C and Handmade C fixtures. Each candidate receives its official Apple reference and fresh independent replicas. Native linker rejection remains a measured outcome, not a reason to substitute LLD.

Original iSim workspaces and projects use pinned iSim on Linux and Xcode on macOS. The focused `isim-project-sdks` scenario selects every registered original iSim project on iSim, the newest original MiniDarwin and Scalino iOS, using the intersection of each project's and SDK's declared targets. It keeps the baseline Clang/LLD and pinned project builder fixed, including the declared Swift candidate for Swift projects. This tests independent SDK substitution in actual project builds rather than just direct compilation; incomplete SDKs and unavailable frameworks remain measured rejections. Compare the separately retained executable and complete unsigned payload with the original project's native Xcode reference. Swift cases use the pinned Nixpkgs stage-2 candidate; upstream version and framework requirements remain real constraints. The original [HelloAppClip project](https://github.com/kolabs-dev/isim/tree/a9d8a1b82ef570e925c3d950706c8e8447f59a91/isim/samples/HelloAppClip) extends focused coverage to an application with a nested App Clip target. Its native Embed App Clips phase is documented and checked by the [upstream build test](https://github.com/kolabs-dev/isim/blob/a9d8a1b82ef570e925c3d950706c8e8447f59a91/isim/tests/ui/test_appclips.py). Preserve the original unsigned bundle and compare its bytes, without simulating installation, running UI tests, or manufacturing missing clip products; current conformance builds remain unqualified. The LLVM application suite uses original CMake directories and native Ninja completion evidence, not a runtime benchmark. The focused suite includes [ALAC](https://github.com/llvm/llvm-test-suite/tree/28d2f36a29e8bb5de329a828f07729de66df0a9c/MultiSource/Applications/ALAC): the original C/C++ encoder and decoder subdirectories select their own native executable targets and endian flags. No separate codec build recipe or runtime audio test is introduced; compilation remains unqualified. The pinned [kimwitu++](https://github.com/llvm/llvm-test-suite/tree/28d2f36a29e8bb5de329a828f07729de66df0a9c/MultiSource/Applications/kimwitu%2B%2B) directory adds the original C++14 `kc` code generator, with its upstream compilation flags and native data rules. The experiment compiles it, not executes its code-generation workload. The pinned [hbd CMake target](https://github.com/llvm/llvm-test-suite/blob/28d2f36a29e8bb5de329a828f07729de66df0a9c/MultiSource/Applications/hbd/CMakeLists.txt) adds a multi-file C class-file decompiler using its original configuration header and data rule. Compare fresh executable bytes without running the decompiler or treating its Java input as a Mach-O product; successful compilation remains unverified. The pinned [SIOD CMake target](https://github.com/llvm/llvm-test-suite/blob/28d2f36a29e8bb5de329a828f07729de66df0a9c/MultiSource/Applications/siod/CMakeLists.txt) adds the original C Scheme interpreter, retaining its upstream Unix feature macros, warning flags and math-library linkage. SDK incompatibilities remain measured build outcomes; the interpreter and its input script are not executed. The pinned [D parser generator](https://github.com/llvm/llvm-test-suite/blob/28d2f36a29e8bb5de329a828f07729de66df0a9c/MultiSource/Applications/d/CMakeLists.txt) adds the original `make_dparser` C target, including its checked-in grammar implementation and upstream feature and warning flags. The native grammar-processing workload is not executed; no parser regeneration or compatibility patch is introduced. The pinned [JM H.264 reference codec](https://github.com/llvm/llvm-test-suite/tree/28d2f36a29e8bb5de329a828f07729de66df0a9c/MultiSource/Applications/JM) adds the original `ldecod` and `lencod` C17 executable targets through the upstream parent CMake directory. Preserve their native large-file macros, common-symbol handling and math-library linkage. Compare retained executable products without executing video workloads or supplying replacement SDK declarations. Simulator, C23 and optimisation coverage follow the selected catalogs; they are unqualified until measured. The focused `llvm-lto-versions` selection compares ordinary optimisation, ThinLTO and full LTO on the same upstream Float directory and newest MiniDarwin SDK across matching pinned Clang/LLD releases and all declared SDK targets. Each mode retains two independent fresh builds and its native Apple reference; unsupported LTO or SDK functionality remains a measured failure. The focused `bundle-resources` selection independently builds all declared direct resource fixtures (including their resource-free control) on MiniDarwin, Scalino iOS and iSim for their declared targets. Compare original executables and canonical payload archives separately; unsupported framework builds remain measured outcomes.

The focused `apple-linker-controls` scenario establishes a native-only baseline: two independent builds per installed Apple linker on every declared Apple target, for minimal assembly, minimal C, Handmade C, Foundation and UIKit fixtures. The isolation pairs vary only the linker selection; native failures remain measured outcomes. No public SDK coverage or relink is implied.

### Native regression selection

Each lit request declares `llvm` (the pinned test-source release), `project`, `directory` and `tests` (null for native discovery). Clang requests also declare `compiler`; LLD requests declare `linker`. Examples:

```nix
regressions = [
  { llvm = "18"; project = "lld"; directory = "MachO"; tests = [ "arch.s" ]; linker = "llvm22-upstream"; }
  { llvm = "22"; project = "clang"; directory = "CodeGen"; tests = null; compiler = "llvm18-clang"; }
  { llvm = "22"; project = "llvm"; directory = "MC/MachO"; tests = null; }
  { linker = "cctools"; compiler = "llvm22-clang"; }
];
```

The final request runs the selected original Apple ld64 Makefiles, not lit. For lit, the upstream CMake site and companion LLVM tools follow the test-source pin, while the declared candidate compiler/linker remains independent. Matched and common-source scenarios use the same route; exact-file selections are merged and native directory discovery takes precedence. A directory-discovery case establishes the planned scope, not the number or names of discovered tests. The structural check verifies the exact source record and selection; for classic ld64 it also checks the original Makefile inventory and target. Each fresh replica must account for its complete selected inventory in native discovery and result records. `complete` describes a validated inventory and exit status, not a pass count: native `FAIL`, `XPASS`, `UNRESOLVED`, `TIMEOUT`, `XFAIL` and `UNSUPPORTED` outcomes remain distinct. `SKIPPED` or `EXCLUDED` makes selected coverage unavailable; missing or duplicate result records cannot establish coverage. Native `UNSUPPORTED` is an upstream test outcome, not a planner exclusion or a successful execution of that test. Preserve native reports and exit semantics, not a second expectations database.

### Controlled component isolation

Use `isolation` with ordinary application groups, or select `component-isolation`. The generic control uses the newest original MiniDarwin SDK and the iSim SDK on their declared targets, rather than the historical version-aligned stub variant or a hardcoded simulator target. Apple references follow the selected target union. The planner pools eligible isolation requests and their actual references across the selected groups, including across named scenarios. It pairs cases with the same fixture, target and direct-build profile for single-component changes or joint host+SDK changes. Unlike relinking, isolation groups do not impose separate pair boundaries. A host-only interpretation requires matching verified public SDK NARs; a joint host+SDK change does not isolate either alone.

### Shared-object linker diagnostics

Select `sdk-stub-differences` to compare the original r21 archive, platform-retargeted stubs and version-aligned stubs with the same ordinary upstream Clang/LLD on Linux and macOS. The host-only comparison checks actual public SDK NAR identity; SDK-only comparisons vary the preparation stage. Linux shared-object diagnostics distinguish effects on compilation from effects on linking. The prepared variants are not additional independent SDKs, and no metadata-compatible Mold tool is involved. This control does not establish Apple parity until the original fresh products are measured.

Select `llvm-patch-differences` to compare the current matched LLD release with local patches, ordinary packaging patches only, and pristine upstream packaging on each declared MiniDarwin and Scalino iOS target. Each SDK/target group has the same compiler and Handmade C source and its actual Apple reference. Fresh builds precede directed relinks; compare the two Linux patch contrasts with fixed verified objects before attributing differences to either patch set. Cross-SDK candidate relinks are not added. No patch equivalence or retirement is inferred before measurement.

Use `sharedObjects` with ordinary application groups, or select `shared-object-linking` for the newest original MiniDarwin SDK. Prepared stub and historical metadata contrasts remain separately available through `sdk-stub-differences` and `mold-metadata-relink`. Fresh independent builds execute first. Each shared-object group independently selects compatible direct builds and their actual references with the same fixture, target and source. The union of these pair inventories is deduplicated; combining named scenarios does not add relinks between unrelated groups. Both directed relinks use the original independently verified object from the same run, attempt and replica. Relink outcomes and fixed environment checks remain separate from independent source-build measurements. A cross-host comparison can vary both SDK and linker. Missing or failed inputs leave unknown comparisons, never invented equality.

## Evidence retention

Hestia prepares only locked Nix dependencies. GitHub artifacts transport the current-attempt plan, run identity, original shard outputs and native reports. No measured products or proprietary SDKs are cached. Every fresh case has two independent replicas. After explicit approval, use GitHub's re-run **all jobs** facility rather than re-running only failed jobs; evidence must never mix attempts.

Inspect `results.json` alongside the exact `plan.json` and original shard evidence. The two summary fields answer separate questions:

- `allSelectedMeasured`: every fresh application and native regression replica in the nonempty resolved case inventory has status `complete` or `build-failed`. This excludes structural exclusions and directed relinks; it is not a pass count. A complete native regression inventory may contain failures.
- `comparisonsComplete`: the verifier reached the end of comparison-row collection. Rows may contain null products; relink outcomes may be invalid or missing. It is not a guarantee that every product or relink was measured, or that the subsequent diagnostics succeeded.

The verifier writes fresh observations before starting comparisons, then replaces the report before running diagnostics. Inspect `sharedObjectRelinks` separately for relink outcomes and `commands.json` within each diagnostic directory for attempted commands and their exit/error records. Neither summary field, nor a successful workflow, proves byte equality or test success. Retained native lit JSON and recursive Make reports are authoritative for individual outcomes.

### Interpret byte comparisons

Use the actual per-product records, not an inferred qualification tier. `independentMatches` compares the two fresh replicas of one case. `referenceMatches` compares each candidate replica with each of its two official Apple replicas (four rows). True denotes original byte equality, false an observed byte difference, and null a missing or unvalidated product. To report reproducible byte equality for a selected product, inspect both independent comparisons and all four reference comparisons for that product: every value must be true. Check the replica statuses separately. The verifier can retain individually validated products even when a later build stage fails or another product is invalid; inspect the replica status, stage, native exit and any `productErrors` alongside the hashes. Report such matches only as partial evidence, not successful application parity. For complete application parity, require `complete` for both candidate replicas and both official reference replicas and true comparisons for every required product. For a CMake suite, use the union of all four native executable inventories, not their intersection; an omitted executable is not an equal executable. A matching primary executable alone is insufficient when a bundle is selected. The payload is the defined canonical unsigned GNU tar, not a signed IPA. No comparison establishes runtime behaviour, universal toolchain equivalence, or parity for unselected combinations.

`fixedSdkMatches` and the shared-object link-environment checks constrain causal interpretation; they do not replace byte comparisons. For an isolation row with a confirmed product mismatch, `inputMatches` additionally compares the common required application input records and applicable original host, source and direct linker records. These are raw record comparisons (including paths), not a declaration that the corresponding component was held fixed. Tool checksum records can cover multiple tools; differing records alone cannot isolate a particular tool. Unshared SDK record types are not compared as equivalent identities. They compare retained identity records from the workers, not independently reconstructed toolchains. The source NAR record is checked against the lock, while assembled SDK NAR and application tool checksum records have format checks and manifest integrity checks. Equal records support the corresponding recorded-input contrast; they do not independently certify the inputs or prove all environmental inputs are equal. A null or false identity contrast is not automatically a byte mismatch. Historical relink matches, including metadata-compatible Mold, must remain separate from fresh source-build equality.

Diagnostics run automatically for confirmed unequal original products using pinned upstream tools; further reduction tools remain on demand. The pinned LLVM 23.1.5 revision `392dfff97d29b59d77e5cac6d4b6ef2585fe7117` declares chained-fixup, dyld-info, weak-binding and export-trie inspection in [ObjdumpOpts.td](https://github.com/llvm/llvm-project/blob/392dfff97d29b59d77e5cac6d4b6ef2585fe7117/llvm/tools/llvm-objdump/ObjdumpOpts.td). Its [llvm-dwarfdump implementation](https://github.com/llvm/llvm-project/blob/392dfff97d29b59d77e5cac6d4b6ef2585fe7117/llvm/tools/llvm-dwarfdump/llvm-dwarfdump.cpp) generates section options from [Dwarf.def](https://github.com/llvm/llvm-project/blob/392dfff97d29b59d77e5cac6d4b6ef2585fe7117/llvm/include/llvm/BinaryFormat/Dwarf.def), including debug-info, debug-line, debug-str and debug-line-str. These source-verified native interfaces expose layout and embedded path differences without maintaining another decoder. At the same revision, [MachODumper.cpp](https://github.com/llvm/llvm-project/blob/392dfff97d29b59d77e5cac6d4b6ef2585fe7117/llvm/tools/llvm-readobj/MachODumper.cpp) supplies detailed section records; [MachODump.cpp](https://github.com/llvm/llvm-project/blob/392dfff97d29b59d77e5cac6d4b6ef2585fe7117/llvm/tools/llvm-objdump/MachODump.cpp) includes the file header and load commands in private-header output. Use those views rather than duplicate header tables. Retain the separate opcode binding and chained-fixup views: PrintDyldInfo explicitly does not yet print opcode-based fixups. Their execution on the current experiment products remains unverified; a supported option is not evidence that any particular mismatch was diagnosed. For a confirmed independent product mismatch or divergent measured completion, `independentInputMatches` compares available original host, source, SDK, Xcode and tool identity records for that case's two replicas. It also compares existing native version probes and route-specific driver dry-run output, CMake cache or Xcode build settings as optional raw observations, not required identity gates. Missing records are unknown; equal records do not prove every environment input is identical, and different checksum-record paths do not by themselves prove different executable bytes.

Before artifact expiry, preserve the reviewed commit and lock, original plans, run identity, shard manifests, original products, native reports and logs. Historical artifacts are read-only comparison evidence, never inputs to a fresh experiment. No dashboard, database or second cache is necessary.

The following analysis examples are for separately authorised human use; they do not authorise agents to download, materialise or execute anything.

### Compare historical runs on demand

Use the existing GitHub CLI ([gh run download](https://cli.github.com/manual/gh_run_download)) and native jq/diff; no new workflow, service, database or report schema. From a separate analysis directory, set the actual numeric run and attempt IDs and download each explicitly named report and resolved plan:

```sh
repo=n-a-m-e/apple-sdk-conformance
gh run download "$old_run" -R "$repo" -n "conformance-report-$old_attempt" -D old
gh run download "$new_run" -R "$repo" -n "conformance-report-$new_attempt" -D new
gh run download "$old_run" -R "$repo" -n "resolved-plan-$old_attempt" -D old
gh run download "$new_run" -R "$repo" -n "resolved-plan-$new_attempt" -D new
jq -e --arg run "$old_run" --arg attempt "$old_attempt" \\
  '.identity.run == $run and .identity.attempt == $attempt' old/results.json
jq -e --arg run "$new_run" --arg attempt "$new_attempt" \\
  '.identity.run == $run and .identity.attempt == $attempt' new/results.json
```

Inspect both identities (commit, run, attempt and plan digest), check each downloaded plan.json with sha256sum against .identity.plan in results.json, and retrieve original shard artifacts when needed. To compare a selected case, include its exact resolved definition alongside the original observations rather than treating a reused case ID as proof of identical inputs:

```sh
case_id=handmade-device-minidarwin-21-llvm22-clang-llvm22-upstream-linux
for run in old new; do
  jq -S --arg id "$case_id" --slurpfile plan "$run/plan.json" '
    {definition: ($plan[0].cases
                  | map(select(.id == $id)) | first),
     exclusion: ($plan[0].excluded
                 | map(select(.id == $id)) | first),
     observation: .observations[$id]}
  ' "$run/results.json" > "$run/case.json"
done
diff -u old/case.json new/case.json
```

An exclusion record means the combination was requested but structurally ineligible; inspect its reasons. With neither a resolved definition nor an exclusion, the case was not selected. A resolved definition without an observation indicates absent measurement evidence. These are not interchangeable with a recorded native build rejection. Missing values remain null, not inferred failures. Changed source, SDK, compiler, linker, or flags are visible in the definitions and original verified shard manifests; changed case definitions cannot be treated as a controlled identical-input replay. Host differences and command paths may legitimately differ. Compare raw replica outcomes and retained product hashes as historical observations, then download the original corresponding shard artifacts and use manifest verification, sha256sum and cmp (or diffoscope) for independent byte evidence. A JSON diff alone cannot establish original byte equality. Do not use a historical result as a fresh measurement or expected-failure suppression. The clean branch has no qualified report pair yet, so these commands remain an on-demand procedure, not executed evidence.

### Compare independent native lit outcomes on demand

Follow Mesa and Web Platform Tests' distinction between repeatable and inconsistent outcomes without storing a second expectation database or scheduling automatic retries. Select the same case and attempt from the two independently verified shard artifacts. First check the verified report's corresponding replica entries are both complete and verify the retained SHA256SUMS against the original files. From the two result directories, supply the paths to the original lit.json reports as `first` and `second`:

```sh
jq -n --slurpfile a "$first" --slurpfile b "$second" '
  ($a[0].tests | map({key: .name, value: .code}) | from_entries) as $left |
  ($b[0].tests | map({key: .name, value: .code}) | from_entries) as $right |
  (($left | keys) + ($right | keys) | unique) |
  map(. as $name | {
    test: $name,
    first: $left[$name],
    second: $right[$name]
  }) |
  map(select(.first != .second))
'
```

An empty array means the two verified native code inventories agree, not that every test passed. A differing pair is an observation of inconsistent results, not an estimate of a failure probability. Null identifies a missing test in one inventory; do not convert it to failure or success. The same query can compare two verified cases with an identical pinned upstream test source and selection (for example patched and pristine LLD). Native codes such as FLAKYPASS and XFAIL remain unchanged. Inspect native logs for causes; do not suppress failures or rerun until a desired outcome occurs. No extra report field, workflow, runner or persistent result store is introduced.

### Native timing and environmental variation

The existing lit workers use upstream --time-tests, retaining summaries in worker.log and original elapsed values in lit.json. The native timings are observations of individual runner execution, not comparable performance benchmarks unless environments are controlled. For LLVM application suites use original Ninja logs for compilation timing.

Reprotest is already packaged by Ubuntu 24.04 (https://packages.ubuntu.com/noble/reprotest), and its upstream CLI supports arbitrary build commands and retained artifacts (https://manpages.ubuntu.com/manpages/noble/man1/reprotest.1.html). No usable recipe was established in the pinned Nixpkgs. Do not silently install unpinned APT/PyPI dependencies into a measurement worker. For an explicitly separate on-demand investigation on a Linux host with reprotest installed, record its package version and environment, prepare an isolated upstream fixture directory and a reviewed fresh-build command using the exact locked public SDK/compiler/linker paths from original evidence, then invoke the upstream runner directly, e.g. from that fixture directory:

```sh
reprotest --variations=-all,+build_path,+timezone,+umask \\
  --store-dir=/absolute/path/to/new-results \\
  'REVIEWED_FRESH_BUILD_COMMAND' 'main.o executable' -- null
```

Replace the placeholder with real commands (not a cached Nix application derivation or a replay of measured outputs); make sure both named products are generated in the fixture copy. Retain the original command, selected variations, reprotest output and all original products. No privilege-changing variations are requested in this example. This optional investigation is not a locked conformance measurement, and no reprotest execution or package installation has been performed. It complements, not replaces, independent hosted runner comparisons.

## Historical research and explicit controls

The [previous research log](https://github.com/n-a-m-e/apple-sdk-conformance/blob/6fedb14648276c4a07ddcefec708486ca86e6c83/docs/experiments.md) retains earlier source investigations, counts and implementation history at their original revision. It is not current operating guidance.

## Mold upstream merge control

The standalone [mold-macho repository](https://github.com/rui314/mold-macho/tree/03ee61e0954d031cea5deab3159e328b37626a98) has been merged into [mold](https://github.com/rui314/mold/tree/84882dcf3a014be860bdbb0bacf01c02477f4825). Focused `scenarios = [ "mold-comparison" ];` compares both unmodified source revisions with the existing patched fork on the newest pinned MiniDarwin release and Scalino iOS, for their declared targets, with minimal and Handmade C fixtures. All three candidates use the same native Nix Cargo build recipe; the package name comes from the upstream CLI manifest, with only the two Mach-O target features selected. Source inspection at the linked revisions found that the merged upstream uses UUID version 3 for content-derived UUIDs, but hashes the salt and concatenated page hashes rather than the experimental local leaf and region scheme. Header-padding, stub alignment and single-record unwind implementations also differed. These source findings are not measurements of the current pinned builds. No patched behaviour is silently ported or retired. The merged candidate and its Cargo closure require qualification; this is not a routine scope or activation request.

Mold section-alignment ablations are no longer permanent components or scenarios. Use an explicitly declared focused experiment to compare a modified patch list or native flags against the unchanged Mold control. The patched fork, unmodified fork and merged upstream remain in `mold-comparison`.

## LLVM patch retirement: native layout options

Historical source audit, 2026-12-13: compared the then-current local LLVM patches with [pinned LLVM 23.1.5](https://github.com/llvm/llvm-project/tree/392dfff97d29b59d77e5cac6d4b6ef2585fe7117/lld/MachO) and [LLVM main at a8d64261](https://github.com/llvm/llvm-project/tree/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO). Neither source inspection nor a passing upstream regression proves Apple byte parity. Do not remove a patch merely because its code has moved.

Two layout patches originally introduced for LLVM 22 can plausibly be replaced by native arguments in the small executable fixture experiments:

- `llvm-header-reservation.patch`: the default header pad is 32 bytes. The patch sets a floor of 32, adds 32 for x86-64 and 16 for the iOS simulator. Native `-headerpad` accepts hexadecimal values; for the existing device, Intel simulator and ARM64 simulator targets use 20, 50 and 30 respectively. See the pinned [Driver.cpp](https://github.com/llvm/llvm-project/blob/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1/lld/MachO/Driver.cpp#L1900-L1903) and [headerpad.s](https://github.com/llvm/llvm-project/blob/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1/lld/test/MachO/headerpad.s). This is not equivalent for arbitrary explicit padding, install-name expansion, or non-executable links.
- `llvm-stub-alignment.patch`: x86-64 stubs use two-byte alignment instead of four. Native `-sectalign __TEXT __stubs 2` overrides alignment in [OutputSegment::addOutputSection](https://github.com/llvm/llvm-project/blob/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1/lld/MachO/OutputSegment.cpp#L66-L75), including synthetic sections added by [Writer.cpp](https://github.com/llvm/llvm-project/blob/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1/lld/MachO/Writer.cpp#L1079-L1094). ARM64 already uses four. See [sectalign.s](https://github.com/llvm/llvm-project/blob/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1/lld/test/MachO/sectalign.s).

A subsequent Git tree comparison against [LLVM main at 96de7a72](https://github.com/llvm/llvm-project/tree/96de7a724fb1213c590ec1cb17584861097a39af/lld/MachO) found identical blob identities for Driver.cpp, ExportTrie.cpp, Options.td, OutputSegment.cpp, SyntheticSections.cpp, UnwindInfoSection.cpp and Writer.cpp at both audited revisions. The source findings below therefore remain applicable to those files at that revision; this is not a claim about subsequent upstream revisions, other files, or compiled parity.

Remaining source differences at the audited upstream main commit (mapped to the current patch suffixes; the original audit used some `18-` prefixes):

| Local patch suffix (LLVM prefix omitted) | Historical source finding |
| --- | --- |
| bind-only-offset | [Driver.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/Driver.cpp#L1342-L1362) now selects arm64e formats; ordinary arm64 and x86-64 still use DYLD_CHAINED_PTR_64, not the local bind-only offset format. |
| chained-empty-string | [SyntheticSections.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/SyntheticSections.cpp#L2895-L2911) still starts the import string table at offset zero, without the extra initial NUL. |
| compact-unwind | [UnwindInfoSection.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/UnwindInfoSection.cpp#L540-L568) retains singleton common encodings and [allocates full second-level pages](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/UnwindInfoSection.cpp#L628-L634). |
| dylib-timestamp | [Writer.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/Writer.cpp#L340-L346) still emits zero rather than two for ordinary LC_LOAD_DYLIB. |
| export-trie | [ExportTrie.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/ExportTrie.cpp#L304-L317) still iterates node offsets to convergence, not the local postorder serialization. |
| indirect-symbols | [SyntheticSections.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/SyntheticSections.cpp#L1821-L1858) still places GOT entries before stubs. New arm64e handling means this patch needs review before any future port. |
| load-commands | [Writer.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/Writer.cpp#L915-L922) still places encryption info early and has no LC_SOURCE_VERSION emission. The hidden source_version option in Options.td is not evidence of implementation. |
| page-linkedit | [Writer.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/Writer.cpp#L1288-L1291) still records the final segment's unrounded size. |
| stub-binder | [Driver.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/Driver.cpp#L1689-L1704) still opportunistically references dyld_stub_binder without a chained-fixups guard. |
| symbol-strings | [SyntheticSections.cpp](https://github.com/llvm/llvm-project/blob/a8d64261bc4d45209be621bd01a4349aa99e50dd/lld/MachO/SyntheticSections.cpp#L1625-L1706) still inserts names on encounter rather than sorting external and undefined symbols first. |
| runtime-includes (retired) | Removed after eliminating its getenv/strtoul consumers. |

During that audit, the compact-unwind and chained-string patch pairs were consolidated into one patch each: their added and removed lines were identical, and only one differing context line per pair needed removal. All eight shared hunks each have exactly one full preimage match in the pinned upstream LLVM 17–23 source files, without context fuzz. This is a source-context check, not a Nix package build or a parity measurement. The subsequent source-context audit applied all 24 hunks of the 11 common patches in order to the six affected files of pinned LLVM 17 (6009708b4367171ccdbf4b5905cb6a803753fe18), with one exact preimage match per hunk. The pinned Nixpkgs LLVM 17.0.6 LLD recipe uses the same lld source root and native patch phase. Both layout patch hunks also match exactly once in each pinned LLVM 17–23 SyntheticSections.cpp, with the required arch() and platform() accessors present. Applying the complete 13-patch series sequentially to LLVM 17 produced 26 unique exact preimage matches. These are historical preimage checks for the audited patch series, including the subsequently retired runtime-includes patch, not validation of every current derivation. The current ordered inputs are authoritative in [ci/linkers.nix](../ci/linkers.nix) and the resolved plan. The ordinary upstream control retains distribution packaging patches; the pristine control omits them. Neither is the local behavioural patch series. The native-argument ablation includes the original LLVM 22 selection and extends it across the pinned releases, but its limited fixture and executable interface scope cannot justify retiring a patch for all linker interfaces. Build and binary parity qualification remain outstanding.

### Focused native layout ablation

[experiment.example.nix](../experiment.example.nix) is now the actual native-layout experiment definition and is included in the existing structural checks. Copy it to experiment.nix only on an explicitly approved experiment branch. There is no separate variant framework or duplicated sample in this document.

The example compares each registered patched LLVM release with three temporary components per target: replace header reservation only, replace stub alignment only, and replace both. Source inspection at [LLVM 17.0.6](https://github.com/llvm/llvm-project/tree/6009708b4367171ccdbf4b5905cb6a803753fe18/lld/MachO) and [LLVM 23.1.5](https://github.com/llvm/llvm-project/tree/392dfff97d29b59d77e5cac6d4b6ef2585fe7117/lld/MachO) confirms the same native hexadecimal header-padding default and section-alignment override in Driver.cpp and OutputSegment.cpp, with Writer.cpp routing synthetic sections through that override. This supports testing the alternative across the pinned release range, not claiming equivalence across it. The device and ARM64 simulator retain the native four-byte stub alignment; the Intel simulator supplies the native two-byte section-alignment argument. All three targets use their corresponding native header-padding value. Other patch inputs, compiler, SDK and fixtures remain unchanged.

The example derives its Linux cases from the pinned release catalog and explicit fixture, target and linker variant selections. Read the resolved plan for exact case and reference inventories and the corresponding two-replica shard matrices, rather than copying a release-dependent execution count into this guide. Its isolation groups automatically compare original objects, executables and payloads between each unchanged patched control and its ablations, as well as retaining each candidate's Apple reference comparisons. A passing small-fixture comparison would not establish equivalence for arbitrary linker invocations or upstream lit regressions. No patch is deleted by this example and no execution is authorised.

### Recovered Mold Apple metadata compatibility control

Focused `scenarios = [ "mold-metadata-compatibility" ];` selects Handmade C, MiniDarwin 21 and its prepared variants, Clang 22, device and Intel simulator, with ordinary Mold and `mold-apple-metadata-compat` against the original native Apple modern linker. Both use the same pinned standalone Mold revision and five existing patches; the compatibility variant adds only the source writer change to tool 3 / packed version 80609536 (1230.1.0), recorded in the resolved linker definition and patch hash. It is not genuine Apple linker provenance and is excluded from the routine and generic alternative-linker scopes. No reference object, UUID or finished executable is copied or rewritten. The shared worker and verifier compare fresh objects, executables and full unsigned payloads, with two independent replicas per case.

Historical evidence: [main run 48878118585, comparison job 150313667197](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48878118585/job/150313667197) passed all four UUID-bearing executable relinks (two architectures, two previously compiled object origins). SHA-256 ARM64 `05a732f74feabc040be7e808dc74bd9954c374071c2fc05b33b5a5b3f9e22ee4`; Intel simulator `64ca75804299d4d78d8279b4f17a84d929d930722a5655b7dc351df69e35d28d`. That run used prepared, version-aligned public stubs. The focused scenario selects ordinary and metadata-compatible Mold on the original r21 SDK, and the metadata-compatible linker alone on the retargeted and aligned variants. The first contrast varies the writer metadata patch; the second varies SDK preparation with that patch held fixed. The selection is not a full factorial: it does not measure the effect of the metadata patch on either prepared SDK or establish that the two effects are independent. Use `sdk-stub-differences` for the separate ordinary upstream Clang/LLD SDK-preparation control. The verified r21 archive and manifest are shared; no archived binaries, reference objects or SDK files enter the fresh build. The retargeting applies the historical platform-only substitutions to public TBDs. The aligned variant additionally declares libSystem current version 1356.0.0 (observed in the [earlier Apple SDK alignment run](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48516544658)) and compatibility version 1.0.0 (explicit candidate; the historical Mold log did not expose the actual value). It changes only the umbrella document and retains exports and child documents. These are prepared controls, excluded from generic SDK sweeps and routine scopes. Fresh compilation, actual version agreement on both targets and complete application parity remain unverified. No CI activation or lock generation is authorised by adding this scenario.
