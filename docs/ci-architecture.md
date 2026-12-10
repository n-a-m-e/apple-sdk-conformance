# CI architecture and migration

Audit before this change: 56 workflow files, 503,786 bytes, including 33 Handmade C workflows. These are file counts, not job counts. The largest files are research (46,430 bytes), retarget (37,092), official Xcode (34,411) and minimal Linux SDKs (29,517).

## Upstream patterns

- [Rust CI](https://github.com/rust-lang/rust/blob/main/.github/workflows/ci.yml) and [job registry](https://github.com/rust-lang/rust/blob/main/src/ci/github-actions/jobs.yml): one calculated job matrix; separate PR/try/auto scopes and shards.
- [LLVM libc++](https://github.com/llvm/llvm-project/blob/main/.github/workflows/libcxx-pr-conformance-tests.yaml): staged signal-first test suites; [LLVM test suite runner](https://github.com/llvm/llvm-project/blob/main/.github/workflows/llvm-test-suite-run.yml): reusable execution and artifacts.
- [Nixpkgs](https://github.com/NixOS/nixpkgs/blob/master/.github/workflows/README.md): reusable workflows, comparison stages, distinct concurrency groups; do not copy elevated PR permissions.
- [iSim](https://github.com/kolabs-dev/isim/blob/main/.github/workflows/ci.yml): build and ABI checks, artifact/cache fan-out to runtime matrices and aggregate status.
- [Rustup](https://github.com/rust-lang/rustup/tree/main/ci/actions-templates): generated workflow templates and separate trigger scopes; prefer Nix-generated data over committing generated YAML here.

## Target structure

Registry -> plan (scope, selected lanes and expected artifacts) -> independent build replicas -> pair comparison -> diagnostic comparison -> generated coverage report. Keep discovery, compile/link diagnostics and fresh qualification distinct. A blocked parent may defer a child but remains visible in the denominator. Group diagnostic links by linker, target and replica so SDKs share the expensive linker setup; never share a candidate output between qualification replicas. Cap matrices below GitHub's 256-job limit and split large scopes into cohorts. Keep a smoke scope and a targeted experiment scope, then explicit full conformance. Do not automatically cancel ongoing conformance; only superseded cheap checks may be cancelled. Cache pinned toolchain dependencies if appropriate, not candidate application outputs in fresh builds. No Docker, paid runners or services.

## First migration

The existing linker registry now feeds ci/alternative-plan.nix. Both sweep and comparison consume a single scope selection. Plan assertions check unique job identity, paired replicas and matrix bounds; the selected plan is uploaded. The historical snapshot and recovery workflows call one reusable artifact-only workflow, retaining their original artifact names and source runs. Checkout precedes downloads. Validation evaluates all scopes and lints these workflows, without compiling apps or SDKs. Existing running experiments are unaffected. This is a pilot; other experiment workflows are not migrated yet.

Next consolidate classic clean wrappers (Zig, Scalino, RavynOS, iSim), then unify source/reference IDs and evidence manifests across build families. Migrate only when existing reports and exact qualification checks have been verified. Archive completed investigations by commit/run ID, not by deleting evidence.

## Classic recovery migration

The four original workflow entry points now delegate to reusable-classic-recovery.yml; they are manual-only aliases to preserve history without auto-triggering duplicates. The central classic-recovery.yml dispatch selects a cohort from ci/classic-recovery.nix. The registry includes adapter, target, scope, TAPI requirement, pinned native/open evidence run and historical comparison run. Compilation remains in the existing adapter workflows; link replicas remain on separate hosted runners. Each newly produced link artifact receives an evidence.json envelope and SHA-256 manifest, verified before the unchanged strict comparator. Historical artifact aggregation is separate from qualification and retains every row and stage classification. The dashboard currently covers the four classic recovery cohorts; other families must be added only after mapping their evidence schemas. No new application builds are launched by the migration. The pilot alternative-plan invocation now explicitly imports and applies the Nix function in impure evaluation mode; only the scope environment variable is used. The previous reusable artifact comparison pilot passed, but the planner validation had failed on function evaluation and is being corrected.

## Native reference and evidence migration

The ARM64 fresh LLVM23 and simulator UUID callers now share reusable-native-reference.yml, with unchanged target-specific artifact names and separate clean macOS runners. Their launchers are manual-only to avoid repeating expensive native builds during refactors. The native build command and strict comparison gates are retained. Classic recovery and alternative-linker sweeps share record-evidence, which hashes the artifact tree in a temporary file outside that tree. Evidence envelopes identify the run and replica but are not themselves a reproducibility result. The reference-evidence.nix registry centralizes immutable native/official-open/shared-control run IDs; migration of other consumers is incremental. Existing reports and artifacts remain intact.

## Shared assembly and broader evidence reporting

ci/assembly-plan.nix selects the existing retarget, research and minimal SDK scopes from their respective registries, verifies unique lane identities and matrix bounds, and preserves independent replicas. The upstream-specific assembly implementations remain separate; the change does not combine SDK contents or alter compilation inputs. Retarget and minimal share resolve-handmade-tools, which realises a batch of pinned Nix packages then records each output path in the original order; no cross-run candidate output cache is introduced. Orchestration-only edits to those three launchers no longer auto-start compilation; underlying registry changes and manual/reusable invocation still do.

The unified dashboard collects seven historical artifact families, retains their native schemas and hashes, and reports modern diagnostic byte differences separately from fresh comparisons. Its capability planner reports missing original-input modern equality evidence for the current clean cohort. The global full-suite gate stays closed until there is a separate full-suite qualification proof. It does not schedule builds or imply that the clean cohort covers every active SDK. The existing exact match requirement is unchanged. The preceding CI validation run 48635761053 passed; this migration requires its own validation.

## Release acquisition and full catalog reporting

All three assembly families now use the shared pinned-tool resolver. Retargeted SDK releases, iSim/touchHLE and fresh MiniDarwin use a common digest-verified release acquisition helper: exact repository/tag/name/digest, recorded release metadata, and SHA-256 validation before extraction. Archive-specific layout logic remains in its original adapter. The central experiment index imports existing registries rather than duplicating data. The dashboard expands to 14 historical evidence sources and includes the entire declared SDK catalog and application matrix as planned coverage, not measured compatibility. Modern simulator alignment and combined experiments remain diagnostics. CI exercises the shared tool resolver with small pinned tools and checks migrated workflow syntax. The previous dashboard and planner passed (48636817666, 48636817620); new changes require validation. No application qualification gate has changed.
