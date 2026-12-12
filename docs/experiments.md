# Disposable declarative experiments

Create a branch from a reviewed clean-conformance commit; copy experiment.example.nix to experiment.nix.
The focused planner selects exact cases and adds their native references. Two fresh independent replicas
remain mandatory; ordinary scopes do not expand with focused-only variants.

## Compatibility and runtime options

Use `compatibility = [ "compact-unwind" "stub-binder" ];` to replace the default feature set.
Feature names and dependencies are in ci/compatibility.nix. Required shared includes are added automatically.
Related hunks are kept together (e.g. bind-only-offset modifies a header and implementation).
Use `compatibility = [];` for no project compatibility patches. Runtime keys are validated against the
selected features. An explicit `runtime = {};` disables all switches; an omitted runtime enables the
default switches for the selected features. False is represented by absence, not the string "0".
The same archived runtime configuration is used by both application and lit runners.

Each LLVM release has three focused controls: the existing patched variant, `llvm22-upstream`
(no project patches, Nixpkgs packaging patches retained), and `llvm22-pristine` (no project or Nixpkgs
patches; the build may fail if packaging patches are necessary). Mold has `mold-upstream`.
Cctools already builds pinned portable upstream source without custom compatibility patches.
No control adds jobs to ordinary scopes. Comparing a patched variant with a pristine build does not
make either Apple provenance. Synthetic metadata remains diagnostic-only.

All SDK/compiler/linker overrides use the same standard Nix patch resolver and typed package override
function. Local diffs are hashed; remote patches require SHA256 SRI hashes. Native Apple tools and SDKs
cannot be patched. Typed options: SDK `retarget` (boolean), Linux tool `doCheck` (boolean), LLVM linker
or Clang `cmakeFlags` (restricted -D options), LLD `packagingPatches` (boolean). No arbitrary shell hooks.
SDK target and fresh-reference stub alignment are shared parameterized transforms, not vendored sources.

## Input locks and checks

ci/source-lock.json centralizes Git revisions and independently retrieved tree IDs, existing SDK archive
SHA256s, LLVM release SHA256s inherited from pinned Nixpkgs, and Actions commit pins. Nixpkgs dependencies
and upstream Cargo.lock are reused. This is a revision/content manifest, not a generated flake.lock:
Nix NAR hashes have not been generated. No source trees, Apple SDKs, binaries or results are committed.
ci/check-registry.nix checks patch coverage, unused permanent definitions, pinned workflow actions,
the lit revision and unpatched controls. The focused planner rejects unused experiment variants.
The checks are included in the existing ci/check-plan.nix, without an additional workflow.

Review: nix eval --json --file ci/check-plan.nix. Focused plan: nix eval --json --file ci/plan.nix --argstr scope focused.
Only after approval change ci/start.json to {"scope":"focused"} on experiment/**. Do not commit that file
during design. Keep conclusions in GitHub issues, promote only useful changes and delete the branch.
Linux dependency caching remains separate by replica and GitHub ref; no cached application products.
Source patch splitting and structural checks require fresh Nix evaluation and build parity before qualification.

## Flake, impact analysis and focused testing

The flake exposes Linux package derivations and structure checks on Linux/macOS. All input URLs pin exact Git commits; NAR-based flake.lock still needs to be generated and reviewed with Nix (nix flake lock; nix flake metadata --json). Do not invent NAR hashes. No automated run is activated by these files. Once locked, use nix build .#checks.x86_64-linux.structure and nix eval --json .#lib.dependencySnapshot. Compare previous/current **definition** snapshots through lib.affected with the current plan; no historical test artifacts are consumed. The affected selector includes native references, candidates affected by changed reference definitions, changed derivation paths, runtime definitions, and conservatively selects everything when shared code or Nixpkgs changes. It is an explicit API, not yet an automatic CI trigger. Focused planning directly constructs requested cases and their references.

SDK assembly is an archive/tree function with explicit root selection; existing release SDKs share it. Alternate Clang 18–23 definitions are focused-only except Clang 22. For lit use regressions = [{ linker = "llvm22"; tests = [ "arch.s" "uuid.s" ]; shards = 2; }]; only registered suite tests are supported. Native lit sharding runs sequentially within each replica job and the verifier checks the union exactly. Declare comparisons = [{ candidate = { ... }; control = { ... }; }]; both cases must be selected. The report compares identical fixture/target/compiler/SDK inputs and independently reproduced outputs; it also reports each side's Apple comparison.

Set cacheBackend = "hestia" on a focused experiment to pilot the pinned Hestia action and v3.1.0 release. Only Linux dependency derivations are cached, not application products or Apple SDKs. The existing store-cache backend remains default; cacheBackend = "none" disables both. Hestia shares dependency closures within its permitted GitHub cache scope, not independent application evidence. Hestia's local trusted substituter is opt-in; do not treat shared dependency caching as independently rebuilt toolchain provenance. No new workflow.

Versioned qualification criteria are in tests/qualification.json. Exact case/test expected failures need a nonempty issue and ISO expiry; unexpected passes, unmatched lit failures and expired expectations fail the report gate. A measured candidate build failure is still research evidence, not a qualification pass. Diffoscope is optional and bounded to 12 reports, 90 seconds each; its failure cannot substitute for or invalidate exact comparison. No historical results imported. These interfaces require Nix evaluation, package builds and fresh execution before qualification claims.

The structural checks report whether a NAR lock exists and validate every root input's revision, owner, repository and NAR hash syntax when present. Missing lock is explicitly reported rather than fabricated; generate the lock before using flake-based CI. The lit adapter explicitly forwards the resolved CG_ runtime controls to subprocesses rather than assuming lit preserves the parent environment.

## Workflow responsibilities

Twelve workflows replace the generic worker. Conformance calls validate, plan, dependencies, reference, candidate (original and aligned separately), regression and verify. Original-input candidates and regressions can run without waiting for native references; only aligned candidates download reference evidence. The dependency stage realises unique Linux dependency derivations from the plan; consumers use read-only Hestia or restore-only store cache, falling back to ordinary pinned Nix builds if a cache is missing. Cache hits are not qualification evidence. Diagnostics is opt-in and separate from verification. Official apps and reprotest are independently callable/manual; update-locks generates a review artifact without committing it. All triggers remain deliberate. The official source lock uses the existing genuine source NAR hashes (not historical results) for the six successful reference routes, with native macOS inputs kept local. No historical binaries or reports are reused. Reprotest uses the pinned iSim SDK and compiler packages; Ubuntu's reprotest version is recorded, not claimed Nix-locked. Core flake NAR lock remains to be generated and reviewed. Manual dispatch of workflows absent from the default branch may require a deliberate activation mechanism or promotion to the default branch. No workflows have been run during migration.

Four recovered macOS-origin SDK routes (Scalino, PureDarwin, Zig Darwin, TinyGo) now use the same SDK interface. They are retargeted diagnostic controls, restricted to the established classic/LLVM22 routes. TinyGo rebuilds upstream's original link-only assembly for the target; reference-derived dylib metadata alignment is not yet implemented. Scalino delegates to its upstream Nix derivation; the Maven mirror fallback is available in its recipe but not yet wired to the dependency worker. Eight fresh classic case definitions are mandatory measurements, not imported results. The old classic direct-link default (no forced chained fixups) is restored. SDK builds and full parity remain unverified.

The matching-release LLVM 22/23 regression suite restores three extra upstream tests (platform-version.s, dylib-version.s, load-commands.s) and exact release commit pins from main. Cross18 controls remain; full/experimental scopes additionally require the matching patched and upstream variants. Focused regressions can specify `suite = "matching";` and test subsets. Each plan records the exact source definition and inspection tool version. Mandatory regression qualification requires all selected suite tests, not just the cross-version subset. These are fresh definitions, not imported historical results.

The opt-in Hestia dependency stage now includes a separate fresh consumer runner. It re-evaluates the same derivation/output identities, requires at least one absent root, disables local builds, and compares canonical recursive closure metadata, recomputed root NAR hashes and selected executable hashes. Explicit seeding also registers roots already substituted before Hestia's build hook. This proves verified substitution rather than independent toolchain compilation; it does not attribute all substitutions exclusively to Hestia rather than upstream caches. The shared dependency jobs remain opt-in for Hestia and no new workflow is required. Execution is still pending.

LLVM 17.0.6 is restored from the exact historical Nixpkgs pin used on main. `llvm17` is an upstream control, not a claimed port of the LLVM 18–23 compatibility patches. `llvm17-pristine` removes Nixpkgs packaging patches and remains focused-only. Clang 17 is independently selectable. The cross18 regression subset is a fresh measurement; its compatibility with LLVM17 is not presumed. The old package set is pinned as a separate flake input, and the lock checker requires its eventual NAR hash.

Bazel minimal Objective-C, Handmade UIKit and five incremental resource fixtures are restored from pinned upstream sources, initially only on the native simulator modern route. Each replica compiles independently; no historical executable is reused. Bundle templates preserve the prior controlled substitutions, and raw resource input hashes plus exact archive membership are checked by the common verifier. These are controlled packaging and native reproducibility tests, not actual Bazel builds or runtime-resource tests. Foundation/UIKit capabilities are not claimed for open SDKs. All seven added cases are mandatory measurements in their relevant scopes.

Structural planning checks use Nixpkgs lib.debug.runTests with named positive and negative cases. Failures are reported by name instead of a single unnamed assertion. Registry contracts still fail closed. The flake exposes dependencyJobs only when the current resolved plan is present, for dependency-only matrix evaluation. A malformed flake outputs binding was corrected. No evaluation has been run yet.

`cacheBackend = "hestia-matrix";` is an opt-in native Hestia matrix pilot. It requires a reviewed core flake.lock, evaluates only the selected dependency outputs with nix-eval-jobs through Hestia, and builds missing outputs by derivation path. The plan is included through a path flake URL, so the untracked resolved plan is visible to Nix. After the matrix finishes, a separate runner substitutes the complete selected roots with local builds disabled; the existing independent consumer verifies hashes and recursive closures. The original serial Hestia and store modes remain available pending fresh parity. Shared uncached transitive dependencies may still be built by more than one matrix worker (upstream Hestia limitation). Application binaries are never matrix dependency jobs.

### Upstream Mold runtime suite

The thirteenth workflow, runtime.yml, delegates to the pinned Mold Cargo integration harness on macOS only. The two genuine upstream and patched variants use identical source/patch selection as the package builder, then build afresh using the upstream Cargo.lock and pinned Nix Rust tools. Cargo may fetch lock-checked crates; no Apple SDK is copied or cached. Native host, dual host architecture and arm64 iOS simulator modes are explicit. The suite selects upstream test-name substrings, not a claim that exactly ten scripts run; inventory and status coverage are checked, and all-skipped is not success. Logs, status and JUnit are retained independently for both replicas. This is separate native behaviour evidence, not Linux SDK or binary equality qualification. Actual upstream harness execution and available simulator runtimes remain to be tested.

The shared evidence reader is now importable and has twelve independent unittest fixtures for integrity, missing artifacts, duplicate and traversal paths, symlinks, wrong replicas and wrong run attempts. Validation executes those tests without application builds. Fresh reports include JUnit XML; build failures and incomplete evidence remain visible even if the research measurement gate allows a measured failure. JUnit comparison entries report Apple equality as an observation, not a mandatory claim. No historical data is used.

### Independent SDK capability measurements

`sdk-capabilities.yml` selects each registered SDK/target and two fresh replicas. Public header/API probes and numeric ABI constants are compiled using the original/compiled SDK, never executed. The linked SDK is measured separately for four public symbols with the unmodified LLVM22 linker, and available libSystem text stubs are parsed with TAPI archive --verify-arch. This is architecture/parser evidence, not full export-list or platform validation. Official SDKs remain on macOS; only numeric facts, outcomes and compiler identity are uploaded. The report compares reproducible observations to the same-attempt Apple target reference. Missing evidence fails the report; measured API/ABI differences are retained as observations, not automatic whole-SDK qualification. Existing planner capability declarations remain hypotheses until fresh tests run. No historical results imported.

### Apple classic linker upstream regression pilot

The pinned public ld64-956.6 source includes original Makefile regression tests. `classic-regression.yml` starts with weak_import-r and commons-alignment, which require only Clang's resource headers and relocatable object linking. The runner supplies the packaged Linux cctools linker and LLVM nm, with explicit Make overrides instead of internal Apple SDKs. Upstream PASS/FAIL helpers and nonzero make exit determine success. Both replicas must complete and agree on tool/source identities. No upstream test sources, SDKs or binaries are committed. This is an unexecuted pilot for two tests, not full classic linker qualification. More tests requiring Apple-only helper utilities need adapter review before inclusion.

### Automated discrepancy reduction

`reduce.yml` uses pinned Nixpkgs C-Reduce on public Handmade C. The initial policy compares upstream and compatibility-patched LLVM22 on Linux using the same compiler, SDK and object. Both links must succeed and the selected byte, UUID or LC_BUILD_VERSION difference must persist. The reducer is bounded and the final predicate is rechecked. Missing discrepancy is distinct from failed measurement. This is compile/link-only, same-host diagnostic evidence, not Apple equivalence or semantic correctness; reduced sources may change program behaviour. No historical artifacts are consumed. Execution remains pending.

Optional diagnostics also use the pinned Bloaty package for section-level CSV comparisons and llvm-readobj for object headers, sections and symbols. Each invocation is bounded; exact bytes remain the authority. LIEF is not yet integrated. No diagnostic tool becomes a mandatory build or qualification dependency.

### Expand coverage through upstream registrations

The matching-release LLVM22/23 catalog now includes 23 tests (previously 7), including 16 additional upstream fixtures: entry symbols, build versions, load-command sequence, chained fixups, export tries, section alignment/order, absolute symbols, unwind folding/stack-indirect encoding, and ARM64 GOT/TLV/thunk handling. Two unchanged YAML tests use upstream yaml2obj to create library binaries; the runner now discovers .yaml as well as .s. The selected fixtures use the existing upstream synthetic macOS libSystem test stub, not an Apple SDK. Assembler backend features are detected using llvm-mc; skipped tests do not qualify. All are present at both existing release pins. The common LLVM18 cross-version subset and smoke scope remain unchanged. Full matching-release qualification now requires the expanded catalog, including both YAML fixtures; focused experiments may select subsets. No new workflow, custom test runner, upstream source copy or dependency pin is needed. Source inspection is not proof of successful execution; Nix/LLVM tool availability and actual upstream assertions still need fresh runs.

The SDK capability registry also grows from five to twelve probe groups using the existing compile-only runner: memory, integer types, floating point, errno, sockets, C11 atomics and locale. Header/declaration availability and selected numeric ABI facts are measured, not general API semantic equivalence or runtime behaviour. Missing probe groups and incomplete numeric ABI records are rejected by the existing comparator. These additions do not expand the separate four-symbol link test. The new definitions are unexecuted and no open SDK is assumed to support them.
