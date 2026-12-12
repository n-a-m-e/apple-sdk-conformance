# Experiments and test scopes

Routine scenarios in `ci/scenarios.nix` declare fixture, target, SDK, compiler and linker groups. The planner adds required native references and rejects invalid combinations. Smoke tests basic assembly and Handmade C with native Apple and Mold/MiniDarwin; full adds classic and LLVM22 routes, additional SDKs and native Objective-C; experimental adds the remaining LLVM versions and resource fixtures. All routine cases use original link inputs (SDK retargeting remains explicitly labelled). The two synthetic/aligned smoke requirements are no longer routine requirements.

On an `experiment/<topic>` branch, copy `experiment.example.nix` to `experiment.nix`. Specify an exact case list, ordered local or hash-pinned upstream patches, explicit runtime settings and regression tests. Synthetic Mold and reference-derived stub alignment are focused diagnostics only. They do not establish genuine Apple equality.

## Upstream suites

- LLVM lit: common four-test cross-version subset and 23 matching-release LLVM22/23 tests, including YAML Mach-O fixtures. Native lit sharding and FileCheck; no vendored tests.
- Mold: upstream Cargo integration harness for native and simulator tests.
- Classic ld64: two public relocatable tests, using upstream Makefiles.
- SDK capabilities: twelve public header/API/ABI probe groups and limited symbol-link/TAPI observations.
- Official apps: six upstream native build routes under one explicit policy.
- Reprotest: controlled path, timezone and umask variations.
- Reduction: C-Reduce same-host differential investigation; not cross-host Apple equivalence.

Ordinary pinned Nix substitution is the routine baseline. The sole optional cache backend is the native Hestia matrix (`cacheBackend = "hestia-matrix";` in a focused experiment), requiring a reviewed core flake lock. The obsolete store and serial Hestia modes are removed. The native Hestia evaluate/build path is used by default when opted in. For the initial cache qualification and subsequent infrastructure changes, explicitly add `cacheProof = true;` alongside `cacheBackend = "hestia-matrix";` to run both independent substitution proof jobs. The proof rejects local builds and requires a previously absent dependency to be substituted. Neither path has been execution-qualified yet. Evidence files and canonical archives use common integrity and packaging helpers. Diagnostics do not change qualification.

Inspect the plan using `nix eval --json --file ci/plan.nix --argstr scope smoke`; run structural checks using `nix eval --json --file ci/check-plan.nix` when execution is authorised. No historical results are imported. All suites need fresh validation before any qualification claim.

Add official app references to the immutable source catalog and the build metadata catalog, reusing an existing adapter when possible. Add Mold harness modes and profile selections to its suite catalog; its workflow consumes the generated matrix. No new workflow is needed for either change.

LLVM regression selections are explicit in `ci/regression-scenarios.nix` (cumulative scopes); adding an LLVM linker variant does not implicitly expand the suite. The suite catalog records test selections and release choices; the exact commits and release versions resolve from `ci/source-lock.json`. The pinned suite catalog defines the required tests for regression qualification.

A new component can be registered without adding it to a routine scope. The registry reports unused definitions for review. Every selected case is required to retain both current-attempt outcomes, so the scenario catalogs alone define coverage. Review changes to those catalogs as changes in required coverage; no duplicate case-ID list is maintained.

LLVM test selections name upstream test paths relative to `lld/test/MachO`. The runner fetches the full pinned tree, delegates selection and execution to that tree's lit launcher, and retains its XUnit reports; no supporting file list is required. New selected tests can use existing upstream Inputs without changes to the download or execution code.

Use the upstream Scalino sysroot function and Nixpkgs' native patch builder directly. The standalone TAPI probe is independent of the libtapi dependency used to build the Linux cctools port; their different tool identities must not be conflated.

For focused LLVM research, set `regressions = [{ linker = "llvm22"; tests = [ "platform-version.s" ]; }];` directly. The path must exist in the selected pinned upstream source. The permanent list remains the qualification contract; additional focused tests do not change routine coverage. Native lit JSON codes are preserved and native XUnit reports are copied without rewriting them. Use upstream lit's native applicability and expected-failure rules. Explicit selections still require PASS; exploratory directory discovery accepts native non-failing outcomes without granting qualification. No local failure-suppression file or aggregate JUnit is maintained.

Optional diagnostics consume the verifier's current-attempt `diagnostic-pairs.json`, validate each payload checksum and delegate recursive archive and binary inspection to diffoscope. No duplicate verification pass or custom section-diff engine is needed.

Focused research can request the complete pinned Mach-O directory using `regressions = [{ linker = "llvm22"; suite = "matching"; discover = true; shards = 4; }];`. Native lit discovers the inventory and runs its own shards. The verifier requires every discovered test to appear exactly once per replica, with identical outcome maps; discovery is research, not a substitute for the explicit qualification contract. The pinned lit versions report all discovered tests before regex filtering, so this interface does not yet expose filters.

Native LLD site pilot: `regressions = [{ linker = "llvm22-upstream"; suite = "matching"; configuration = "upstream"; tests = [ "arch.s" "uuid.s" ]; }];`. This invokes the pinned upstream standalone CMake project against installed LLVM, then runs its generated site with the selected prebuilt LLD drivers. No linker is rebuilt by CMake. The installed LLVM development tree is used in place of an LLVM source build tree, avoiding the standalone source-tree llvm_gtest requirement. Tests needing additional LLVM source-tree files may not be applicable. The generated site and configuration log are retained. This pilot uses native LLD environment semantics and is explicitly diagnostic until validated; the cross-version adapter and qualification contract are unchanged.

Select `compilerSuites = [ "llvm-test-suite" ];` in a focused experiment to run the pinned LLVM test-suite pilot through the common regression workflow. `ci/compiler-suites.nix` selects the upstream Float directory; CMake File API discovers its executable targets. Native CMake and lit execute the build-only experiment; the shared verifier checks complete test results and exact original executable bytes. No target execution or Apple equivalence is claimed.

CMake-based compiler suites consume the native `cmake-toolchain-<suite>` package. It is generated from the existing package selections and passed via `cmake --toolchain`; the retained configuration is compared between replicas. The Generic platform with explicit iOS triple is still a pilot, not a qualified iOS CMake toolchain.

Reprotest now runs the ordinary Handmade/iSim/LLVM22 worker on verified copies of the upstream source in its varied working directories. The build path, timezone and umask variations remain diagnostic-only; the normal build's fixed umask is intentionally retained. The old separate Handmade-specific build script is removed.

Core source pins are edited in `flake.nix`; the corresponding Git tree identity remains in `ci/source-lock.json`. On-demand test fixture pins and fixed-output archive hashes remain in the manifest. Generate and review the native NAR lock with the dedicated lock workflow only when activation is authorised.

Mold application candidates use the native Apple-modern baseline. Project-patched configurations are diagnostic for Apple-equivalence qualification, including default patch sets. Original byte comparisons are still recorded. The separate upstream Mold runtime test route is unchanged.

Linker variants use ordinary ordered `patches` lists (replacing the base list when supplied), `upstreamPatches` and explicit `runtime` maps. No feature-name resolver or implicit prerequisite insertion is retained. Include every required patch in its application order. Runtime switches must occur in the selected local patches and are restricted to project CG_* controls. The existing default patch sequences and runtime values are preserved.
