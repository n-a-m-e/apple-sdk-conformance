# Experiments

Select smoke, full or experimental scope for cumulative routine scenarios in ci/scenarios.nix. On an experiment/<topic> branch use experiment.example.nix as the starting point for experiment.nix and choose focused. Declare exact cases and upstream regression tests. Extend raw component definitions with the example's ordinary Nix attribute merges; packageAttrs passes native attributes directly to overrideAttrs. Local patches retain ordered content hashes, remote patches require fixed hashes, and runtime controls are restricted to numeric CG_* variables. Linker regressions use upstream CMake and lit; select explicit tests or native directory discovery. LLVM application suites use native CMake and Ninja only.

Hestia is the sole project-managed Nix dependency cache; every conformance run requires a reviewed native flake.lock. GitHub artifacts retain measured results, not dependency closures. Original application payload and object equality remain independent observations. Non-bundle fixtures compare their original object and executable directly without a duplicate tar archive. All cases share one observations map and one per-product comparison format. A recorded compile or link rejection, regression failure or nonreproducible Apple reference is a result, not an evidence-transport failure. Inspect allSelectedMeasured, the original replica exits and per-product independentMatches/referenceMatches in the JSON report; a successful workflow does not imply byte equality or regression success.

No execution until explicitly authorised. Use upstream diffoscope and C-Reduce on retained evidence when necessary, not permanent workflows. Select the upstream classic linker tests with `regressions = [{ linker = "cctools"; }];` in a focused experiment; the shared regression workers invoke the original Makefiles.


To compare candidate and control variants, select both as cases. Their verified hashes and retained original files are sufficient; no extra comparison declaration is needed. Results report independent equality and Apple equality without a qualification taxonomy. Each Apple comparison records all available replica pairs even when another product differs or an input identity differs. A null observation means insufficient evidence; false means a measured difference. The experimental scope varies all registered Clang versions with a fixed SDK and linker, and includes packaged and pristine linker controls with a fixed compiler.

Explicit SDK/linker combinations need no capability label or preapproval. Select the combination and let the compiler/linker establish whether it works. Scope names select scenario catalogs only.

The full scope includes Scalino's native iOS device and both simulator architectures. The separate scalino control still measures the macOS-derived retargeted sysroot. Native ARM64 simulator references use the installed simulator SDK and are inspected as simulator Mach-O, not device Mach-O.


The experimental scope also includes the original iSim v0.36.0 PodsApp Objective-C workspace with committed local pod sources, projects and lockfiles. Linux invokes the pinned distribution's isim build command with the selected upstream Clang and LLD; Apple invokes xcodebuild for the same workspace, configuration and x86-64 simulator target. Complete original executable and canonical payload bytes are compared. No proprietary SDK is fetched on Linux. This is an unqualified first project-builder experiment; no Swift toolchain, CocoaPods installation or project generator is needed for the selected local-pod fixture.

The same upstream PodsApp workspace is now selected in both Release and Debug. Two further original upstream project definitions, isim-build-phases and isim-absent-framework, are available for focused selections with SDK isim, compiler llvm22-clang, linker llvm22-upstream and target simulator. They require the pinned Nixpkgs Swift 6.2.4 stage-2 bootstrap compiler, not the current Nixpkgs Swift release. This is a source-built candidate; iSim's unchanged exact Swift compiler check may reject it. Neither is selected by routine scopes until qualified. BuildPhases exercises code generation and script phases; AbsentFramework is an intentional framework-coverage probe. The official Swift.org binary archive has not been independently hash-pinned, so no binary toolchain is downloaded or installed at runtime.

The small Objective-C fixtures from Bazel rules_apple and Handmade UIKit now use the existing cross-host compile/link route. Both hosts receive the same explicit framework and Objective-C runtime library selection. Routine full scope measures two iSim Objective-C cases; experimental scope additionally measures five iSim resource variants and ten MiniDarwin/Scalino native-target framework probes. Missing headers, frameworks or runtime stubs are experimental failures, not assumed support. The canonical resource payload remains distinct from the native project-builder experiment.


The compiler-suite catalog now includes Integer, SetjmpLongjmp, EH, Linpack and Prolangs-C from the pinned upstream tree, plus Scalino C++ and LLVM 21/23 Float controls. Apple references are deduplicated by target and directory. No new test runner or scheduler is added.

The experimental scope includes the original classic ld64 SDK-independent relocatable tests (weak_import-r, commons-alignment, unexported_symbols_list-r). The selected upstream Makefiles need only Clang, ld and nm, and retain their original PASS/FAIL assertions. Apple's original make-recursive.pl runs only the selected directories (two concurrent tests), with explicit SDK-independent tool overrides. The retained make-recursive.txt contains original commands, raw wait statuses (zero is success), stdout and stderr. A shared 360-second timeout replaces the individual 120-second limits. Collection exit is separate from the individual child statuses; the verifier checks exact coverage, not a locally derived verdict. Other inspected tests requiring Apple's objectdump, SDK-linked executables, or architecture-specific no-op branches were not added to this SDK-independent selection.

Compiler suites now select `llvm-c`, `llvm-cxx`, `llvm-float` and the named SDK/compiler controls in ci/compiler-suites.nix. The C group includes eight original upstream directories and the C++ group two. Each group uses a single CMake configuration and Ninja build per replica; Float also remains a separate controlled comparison. The old directory-per-case names are intentionally retired.

Focused experiments may select existing scenario groups with `scenarios = [ "smoke" ];` and append explicit cases, regressions or compiler suites. These named selections are exact groups, not cumulative scopes; regular full and experimental scopes still include lower levels. All routine selection lives in ci/scenarios.nix. The resolved plan records the selected groups.

Select `scenarios = [ "zig" ];` in a focused experiment for eight Linux Handmade C cases using Nixpkgs Zig 0.16.0 and 0.17.1, MiniDarwin and Scalino iOS, and both device and Intel simulator targets. The actual Zig executable runs its native `cc` subcommand with the selected sysroot and recorded compile command; LLVM LLD remains the selected linker. Each case uses disposable Zig caches, never shared measured objects. Clang-style target and metadata flag acceptance is intentionally unqualified; rejection is a measured failure, not a reason to silently change flags. Apple Clang supplies the native references. These cases are not included in routine scopes.

For on-demand diagnostics of downloaded, independently verified original products, use `nix shell --no-update-lock-file .#diffoscope -c diffoscope --text differences.txt apple/executable linux/executable` from a reviewed locked checkout on Linux. The pinned Nixpkgs package supplies diffoscope; no custom comparison engine, routine workflow, or persistent report service is introduced. A diffoscope exit status of 1 denotes a difference, not a failed compilation.

Requested application combinations with incompatible fixture, host, SDK target, compiler or linker constraints remain in the resolved plan as exclusions. The other eligible cases continue. Missing SDK functionality during an actual build is not an exclusion. Unknown component IDs remain errors.

Focused `scenarios = [ "zig-fixtures" ];` selects twelve Linux cases using the original Zig standalone c_compiler/test.c at immutable GitHub mirror revision 18ce961fca33704095d3d09ddbc34703164812d0. The C source is unchanged and compiled by the existing small-fixture route on both hosts. This is a compile/link byte-comparison probe, not execution of Zig's original host-only build.zig test. The separate upstream iOS fixture needs a Zig panic object, and static_c_lib needs a mixed-language archive consumer; neither is misrepresented as an Apple-Clang-only application.

Focused `scenarios = [ "optimisation" ];` selects Handmade C at -O0, -O1, -O2, -O3, -Os and -Oz on MiniDarwin device and simulator with LLVM22 held constant. Five additional app definitions are native Nix merges of the same source definition, changing only the optimisation flag. Corresponding Apple references inherit the same flags. No new build-profile schema or worker is introduced.

To repeat an existing GitHub workflow run after deliberate activation, use GitHub's native re-run all jobs facility (not re-run failed jobs). It retains the original commit/ref, reviewed lock and workflow inputs. Pure Nix resolves the plan again through the normal planning path; each attempt archives its own plan and digest. Compare those digests to establish identical selection. An expired or missing previous artifact does not prevent a fresh attempt, but without its digest exact replay cannot be independently established. All measured products and evidence must be fresh; the same plan does not guarantee identical host images or dependency availability.

Native test-runner exit status, original test codes, inventory coverage and replica/product equality are independent observations. The verified shard's original lit.json and make-recursive.txt are the authoritative individual outcomes; results.json records collection status, not a duplicate per-test map or a copy of the shard checksum manifest. The verifier no longer replaces lit's failure semantics with a second local result-code table or treats reproducibility as a prerequisite for native test execution success.


Focused `scenarios = [ "macho-discovery" ];` runs the original version-matched LLVM 17–23 Mach-O lit directories against 20 registered linker configurations, with two independent replicas each. LLVM 17 has packaged and pristine controls only; LLVM 18–23 also have locally patched variants. LLVM 18 reuses the existing common source. The small matching selections for LLVM 17–21 use the four existing common files, verified present at those revisions; larger selections use native directory discovery. LLVM 17 tools, development libraries and tablegen come from the already pinned older Nixpkgs release (tablegen is in the LLVM package itself). Use `macho-cross-discovery` for common LLVM 18 tests against LLVM 17–23. Full directory discovery remains focused-only and unqualified; additional source trees increase initial lock and storage costs.

Focused `scenarios = [ "llvm-applications" ];` selects the original pinned LLVM test-suite sgefa, oggenc, spiff and lemon C programs plus lambda and minisat C++ programs. The two groups each run against MiniDarwin and Scalino iOS with LLVM 22 on device targets and a deduplicated native Apple reference. Original upstream CMake target inventory and Ninja build evidence are retained; no runtime execution on iOS is claimed. The groups are kept out of routine scopes until qualified. SQLite and Lua are deferred because their native upstream targets also require generated test inputs and additional host-side tooling.

Future larger application milestones include upstream Kotlin Multiplatform templates, PadMint, PeopleInSpace and Day Showcase, but only when a corresponding public-SDK Linux route is available. Their former native-only build infrastructure is deliberately removed.

The LLVM compiler-suite route uses CMake's native iOS platform. On Linux the conventional SDK-name alias refers to the pinned public sysroot unchanged. This is an experiment in native cross-platform build configuration, not an assertion of complete iOS SDK coverage or device execution.

### Existing upstream archive and mixed-language coverage

The original iSim PodsApp workspace already declares `libStaticPod.a`, `libPods-App.a`, `FramePod.framework` and two resource bundles in [its pinned Pods Xcode project](https://github.com/kolabs-dev/isim/blob/a9d8a1b82ef570e925c3d950706c8e8447f59a91/isim/tests/fixtures/PodsApp/Pods/Pods.xcodeproj/project.pbxproj). Release and Debug paired selections exercise those upstream targets without a separate archive builder. The measured products remain the application executable and complete payload; no standalone archive-byte comparison is claimed. BuildPhases is an upstream Swift application with generated Swift sources and shell phases, not a mixed Objective-C/Swift fixture. VendorSDK and CarthageApp depend on generated XCFramework inputs, and RemotePackages uses a placeholder local Git repository URL. Do not treat generated/vendor binaries as independent measurements or synthesize Git identities to enable those tests. Clang textual regression infrastructure still requires its original CMake test dependencies, including llvm_gtest; no duplicate harness is introduced.

Focused `scenarios = [ "llvm-architecture" ];` selects upstream AArch64, Vector and Matrix unit-test directories on MiniDarwin and Scalino iOS. `llvm-more-applications` selects Burg, aha, viterbi, treecc and hexxagon on both SDKs. The existing CMake and Ninja route discovers products; actual configure, compile and link support remains unqualified. Neither selection is in the routine experimental scope.

Focused `scenarios = [ "llvm-sdk-fixture" ];` selects the original synthetic [LLVM 22 simulator test SDK](https://github.com/llvm/llvm-project/tree/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1/lld/test/MachO/Inputs/iPhoneSimulator.sdk) on Intel and ARM64 simulator targets, with patched and packaged LLD. Its unchanged TBD contains limited synthetic exports, legacy platform metadata and no C headers. Failures are expected and meaningful; this is a negative linker/SDK control, not an independent complete SDK. No missing symbols or headers are supplied.

Focused `scenarios = [ "isim-samples" ];` selects the original HelloAssetSymbols, HelloStoryboards and HelloCoreData projects from the already pinned iSim sample tree. These exercise generated asset symbols, mixed source and resource compilation, storyboard processing and Core Data generation through the existing iSim/xcodebuild worker. Scheme resolution, Swift compatibility and resource tool availability are unqualified. No runtime execution, signing or new compiler provisioning is introduced.

Focused `scenarios = [ "macho-llvm22" ];` selects the full matching LLVM 22 Mach-O suite for patched and packaged LLD, with two independent complete runs per linker. Native lit parallelism executes the original suite once per replica. Retain the full discovered inventory and original native JSON; the verifier requires exact test coverage. No extra partition jobs or merge report are maintained. This reduces repeated setup and scheduling overhead but may lengthen individual jobs; the runner time budget remains unqualified.

Focused `scenarios = [ "zig-embed" ];` uses the original Zig C23 `c_embed_path/test.c` and its checked-in data directory. The paired compile route passes the upstream C23 mode and Clang's native --embed-dir option on both hosts. The full source NAR covers the embedded data. This is a source-level probe, not execution of Zig's native host test. Compiler acceptance is measured, not assumed.

Focused `scenarios = [ "llvm-lto" ];` compares the upstream LLVM Float directory at -O2 with LTO off, ThinLTO and full LTO on MiniDarwin and Scalino iOS. The upstream CMake TEST_SUITE_EXTRA_C_FLAGS, TEST_SUITE_EXTRA_CXX_FLAGS and TEST_SUITE_EXTRA_EXE_LINKER_FLAGS options carry the exact flags. Apple reference identity includes directories and flags; no non-LTO reference is substituted for LTO. Only original final Mach-O executables are compared; LLVM bitcode intermediates are not asserted to be Mach-O objects. Inspect native worker.log command traces and verbose build output for effective flags; upstream per-target flags can override them.

For a separately authorised dependency reproducibility check, use native Nix from a reviewed locked Linux checkout, e.g. `nix build --no-update-lock-file --no-link .#sdk-minidarwin-device` followed by `nix build --no-update-lock-file --no-link --rebuild .#sdk-minidarwin-device`. Nix compares the rebuilt derivation output with the existing store output. This is not an independent application build or Apple comparison and must not be counted as one. Do not add dependency rebuilds to routine measurement jobs or cache measured application products.

### Evidence retention

GitHub's artifact expiry is not a durable research archive. Before the run's configured retention expires, download the resolved-plan, shard evidence and conformance-report artifacts for the exact run attempt, together with the matching Git commit and reviewed flake.lock. Preserve original worker manifests, native workflow logs and reports; results.json alone cannot establish byte equality independently. Choose external long-term storage only when required; do not introduce a dashboard or a second cache. Historical artifacts remain read-only comparison evidence, never substitute inputs to a fresh experiment.

Focused `scenarios = [ "zig-sdks" ];` compares four Nixpkgs Zig Darwin SDK controls (0.14.1, 0.15.2, 0.16.0, 0.17.1), keeping Clang 22 fixed and selecting upstream LLD or cctools, device or Intel simulator, and minimal assembly or Handmade C (32 Linux configurations). The existing extraction and retargeting route preserves upstream exports and headers; old releases use any-macos-any, newer releases use any-darwin-any. These are versions of the same SDK family. Exact packaged content and provenance remain unqualified. `zig-compilers` instead fixes SDK and linker choices while comparing four Zig cc versions against the same native Apple references (32 Linux configurations). Neither scenario changes routine scopes. The package version pins and header layouts were inspected; no builds were executed.

Focused `scenarios = [ "open-darwin-sdks" ];` selects two OSXCross Open SDK 26.5 variants (core and full, release 232a9d8) and Bitten's generated libc control. The two published archives are pinned by GitHub release asset SHA-256 and use the existing release assembly path. Bitten uses its original Makefile target and only original headers plus the generated libSystem.tbd. The existing explicit library retargeting remains separate. Select device and Intel simulator for OSXCross, Intel simulator only for Bitten, minimal assembly and Handmade C, packaged LLD 22 and cctools (20 Linux cases, two replicas each). They are not genuine iOS SDKs; actual archive layout, retargeting effectiveness, build dependencies and compilation outcomes are unqualified. Darling Nix exposes a separate sdk output, but its broad runtime build and transitive submodule/SDK library provenance need review before integration.

Focused `scenarios = [ "osxcross-releases" ];` compares all 23 published archives of the same pinned OSXCross Open SDK release 232a9d8. The nine macOS 10.x archives are Intel simulator controls only (no i386 target is introduced); the 14 archives for 11.3–26.5 select both device and Intel simulator. Clang 22 and packaged LLD 22 are held constant; minimal assembly and Handmade C produce 74 planned Linux cases and 148 independent candidate executions. Core and full variants retain their individual SHA-256 digests. A common release catalog replaces repeated target-specific archive records, and one architecture-independent original extraction is shared by both target derivations. Original macOS stubs are retargeted by the existing explicit mechanism, not claimed to be native iOS stubs. Old TBD formats, symlinks, minimum platform versions and actual compile/link results require qualification; no assumption that old SDKs can target modern iOS is made.

Focused `scenarios = [ "minidarwin-releases" ];` compares all three published MiniDarwin SDK releases (18, 20 and 21; release 19 has no SDK archives). Select minimal assembly and Handmade C, device and Intel simulator, packaged LLVM 22 and cctools (24 planned Linux cases, 48 independent candidate executions). Each original SDK is extracted by its own revision-pinned upstream mdrootfs.py verify command, using separately fixed SHA-256 digests for archive, spec and manifest. The generic unpacking path is no longer used for MiniDarwin. Retargeting occurs only after verification; its modified tree is not claimed to match the original manifest. The existing minidarwin identifier still selects release 21. Nix dependency build logs retain the native verifier output; no new evidence parser or release verifier is maintained. All new release inputs and their build outcomes remain execution-unqualified.

Focused `scenarios = [ "llvm-mc-regressions" "llvm-codegen-regressions" ];` pilots original LLVM 22 compiler regression tests independently of SDK and linker comparisons. The first discovers the complete upstream llvm/test/MC/MachO directory, including nested architecture tests. The second selects five original AArch64 and one X86 Darwin CodeGen tests. Three cases, six fresh Linux worker executions, no Apple reference for these upstream compiler assertions. The existing native lit worker configures the unmodified upstream LLVM CMake site with the packaged llvm-config settings and native Nix package build inputs, then links the installed LLVM tools into its fresh test execution directory. No LLVM build target is invoked. Retain actual tool NARs, llvm-config settings, CMake cache and original lit discovery/JSON. Missing tools or configuration failures do not establish compiler regression failures. This configure-only route and any additional site feature differences remain execution-unqualified. The companion focused `clang-regressions` scenario enables Clang through the native LLVM monorepo CMake configuration (not a separate standalone test configuration) and executes five original CodeGen, CodeGenObjC and Driver tests across three cases, two replicas each. Retain the compiler package NAR alongside LLVM tools, the Clang version, resource directory and original generated site. No full compiler build or proprietary SDK is requested. The original Driver tests may use upstream test inputs. This configure-only pilot remains unqualified.

### Explicit focused matrices

Use the same application group format as routine scenarios. For example:

```nix
applications = [{
  apps = [ "handmade" ];
  targets = [ "device" "simulator" ];
  sdks = [ "minidarwin" "isim" ];
  compilers = [ "llvm21-clang" "llvm22-clang" ];
  linkers = [ "llvm22-upstream" ];
}];
```

Each dimension is explicit and nonempty. Use compiler for a single compiler or compilers for a list, never both. Named scenarios, application groups and exact cases combine through the same native Nix expansion and deduplication, with the existing structural exclusion and Apple-reference logic. This example requests eight Linux combinations, excludes two unsupported iSim device combinations, and retains six candidates plus two Apple references. No automatic all-registry product or new workflow is required.

### Native timing and environmental variation

The existing lit workers use upstream --time-tests, retaining summaries in worker.log and original elapsed values in lit.json. The native timings are observations of individual runner execution, not comparable performance benchmarks unless environments are controlled. For LLVM application suites use original Ninja logs for compilation timing.

Reprotest is already packaged by Ubuntu 24.04 (https://packages.ubuntu.com/noble/reprotest), and its upstream CLI supports arbitrary build commands and retained artifacts (https://manpages.ubuntu.com/manpages/noble/man1/reprotest.1.html). No usable recipe was established in the pinned Nixpkgs. Do not silently install unpinned APT/PyPI dependencies into a measurement worker. For an explicitly separate on-demand investigation on a Linux host with reprotest installed, record its package version and environment, prepare an isolated upstream fixture directory and a reviewed fresh-build command using the exact locked public SDK/compiler/linker paths from original evidence, then invoke the upstream runner directly, e.g. from that fixture directory:

```sh
reprotest --variations=-all,+build_path,+timezone,+umask \\
  --store-dir=/absolute/path/to/new-results \\
  'REVIEWED_FRESH_BUILD_COMMAND' 'main.o executable' -- null
```

Replace the placeholder with real commands (not a cached Nix application derivation or a replay of measured outputs); make sure both named products are generated in the fixture copy. Retain the original command, selected variations, reprotest output and all original products. No privilege-changing variations are requested in this example. This optional investigation is not a locked conformance measurement, and no reprotest execution or package installation has been performed. It complements, not replaces, independent hosted runner comparisons.

Focused `llvm-benchmarks` selects original Stanford and Shootout C benchmarks plus Adobe-C++ and SmallPT C++ benchmarks from the pinned LLVM test-suite, using MiniDarwin and Scalino iOS device sysroots. Four Linux suite cases and two deduplicated Apple reference cases use the existing CMake/Ninja route. No benchmark execution on iOS is claimed. `isim-samples` now also selects HelloCoreMLModels and HelloCustomIntents, using their original project definitions and existing Swift toolchain route. These are five candidate projects, not five confirmed successful builds; scheme resolution, resources and framework support remain unqualified. `optimisation-scalino` compares the same six Handmade C optimisation profiles on Scalino's device, Intel simulator and ARM64 simulator targets with Clang/LLD 22 (18 Linux cases plus 18 matching Apple references). It does not change routine scopes. Shared host.txt evidence now applies to all measurement routes, with explicit umask 022. Original environment fields and command logs remain necessary for interpreting results; recording these fields does not establish complete environment equivalence.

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
case_id=handmade-device-minidarwin-llvm22-clang-llvm22-upstream
for run in old new; do
  jq -S --arg id "$case_id" --slurpfile plan "$run/plan.json" '
    {definition: ([$plan[0].cases[], $plan[0].regressionCases[]]
                  | map(select(.id == $id)) | first),
     observation: .observations[$id]}
  ' "$run/results.json" > "$run/case.json"
done
diff -u old/case.json new/case.json
```

A missing definition or observation remains null (not selected or absent), not a failure. Changed source, SDK, compiler, linker, flags or runtime settings are visible in the definitions and original verified shard manifests; changed case definitions cannot be treated as a controlled identical-input replay. Host differences and command paths may legitimately differ. Compare raw replica outcomes and retained product hashes as historical observations, then download the original corresponding shard artifacts and use manifest verification, sha256sum and cmp (or diffoscope) for independent byte evidence. A JSON diff alone cannot establish original byte equality. Do not use a historical result as a fresh measurement or expected-failure suppression. The clean branch has no qualified report pair yet, so these commands remain an on-demand procedure, not executed evidence.

### Darling native SDK control

Focused `scenarios = [ "darling-control" ];` selects the original upstream Darling SDK via its revision-pinned Darling Nix flake and existing package/tree adapter. Minimal assembly and Handmade C, Intel simulator and LLVM 22 upstream LLD or cctools yield four Linux configurations and eight independent Linux executions. The native upstream SDK output is produced by the complete Darling derivation, so preparation may be too expensive for the hosted runner budget; no new substitute trust or local rebuild recipe is added. The original macOS dylibs are not relabelled as iOS; linker rejection is a legitimate probe result if the selected SDK and compiler inputs were established. No ARM64 Darling target is selected. Archive/SDK contents, copied symlink resolution and package build remain unqualified. Xenolith remains a research candidate until its source checkout graph (including Swift Foundation), include_libc layout and iOS platform selection can be pinned and consumed offline using its original Makefile.
