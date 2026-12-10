# Repository instructions

Follow the permanent architectural rules in [README.md](README.md#permanent-architectural-rules) for every change. They are mandatory project requirements, not optional preferences.

- Keep this repository almost entirely declarative Nix definitions, GitHub Actions workflows and supporting declarative metadata/documentation.
- Before adding implementation code, check whether Nixpkgs, an upstream build system or a maintained upstream action already provides the functionality.
- Fetch pinned upstream sources at build time. Never vendor reference apps or SDKs, implement a compiler/SDK or comparison engine, introduce Docker, self-hosted runners or paid infrastructure. Do not add Git submodules without a documented necessity.
- Generate compatibility status from CI evidence. Prefer a single declarative source of truth for reference and SDK definitions and derive execution matrices. Do not hand-maintain a compatibility result table.
- Keep any necessary shell/Python glue minimal; prefer existing declarative alternatives, and document why an adapter is needed.
- Use independent clean builds and strict complete-payload comparisons. Never count missing evidence, mixed toolchains or normalized diagnostic results as a successful official Apple reference. Record source revisions, toolchain and runner provenance, hashes and linked CI evidence. Keep failures visible.
- Do not introduce CommonGround-specific code or make changes to the CommonGround repository as part of this project.
- Use standard free GitHub-hosted runners only. Do not enable paid services or deploy infrastructure.
- Keep changes small and reviewable. Inspect actual workflow outcomes before claiming success.

## Existing consolidation work

The current workflows contain duplicated reference job lists and inline shell orchestration from initial experiments. These are execution definitions, not a manually maintained compatibility results matrix. Consolidate them into a single declarative registry and reuse existing tooling as the next appropriate refactor, preserving verified reference evidence and strict comparison gates. Do not disrupt running experiments merely to restructure files.

## Primary development priority

Extend the automatically generated application × SDK × target matrix (`application-matrix.nix`) and its actual CI evidence. Add reference identity and SDK capability declarations rather than pairwise compatibility tables. Prioritise adding real upstream application build routes for applicable untested combinations. Report unsupported targets, provenance blocks, missing adapters, failed builds, strict reproducibility, cross-Apple byte equality and runtime validation distinctly. Never promote component-only results to whole-app compatibility. Reuse existing workflows and standard tools; retain historic failures and do not relax any qualification gate.

## Immediate testing priority: minimal iOS applications

Prioritise the dedicated `minimal-references.nix` / `.github/workflows/minimal-conformance.yml` suite before expanding the larger application matrix. Start with the upstream Handmade C application, then the Bazel minimal packaging fixture and Handmade UIKit application. For each, compare two clean Linux builds and two macOS builds using the same pinned open SDK and LLVM revision, plus two official Apple builds on macOS. Keep cross-host open-toolchain equality separate from official Apple equality, retain the original complete payloads, and do not count the exit-only fixtures as interactive runtime tests. Diagnose the earliest failing compilation, linking or packaging stage before adding more complex applications. Preserve existing queued and historical experiments; do not rerun the larger application cohort merely to expand coverage while this minimal suite is unresolved.

## Primary immediate success criterion: Linux cross-SDK identity

The immediate goal is to identify which genuinely distinct open iOS SDKs produce exactly the same unchanged unsigned iOS application on Linux. Prioritise the three minimal upstream references and the Linux SDK matrix in `minimal-linux-matrix.nix` and `.github/workflows/minimal-linux-sdks.yml`. Prefer common pinned compiler/linker versions, identical target triples and deployment versions, source revisions, build flags and deterministic packaging. Require two independent clean builds for each SDK, compare complete canonical payloads without modifying executable bytes or removing files, and retain separate executable, object and runtime evidence. Compare all individual available builds descriptively even when an SDK is not reproducible; qualify cross-SDK identity only after both SDKs independently reproduce and their original complete bundles match on the same target. Distinct target architectures, header-only results and shared/combined SDKs are not independent cross-SDK qualification. Keep live-input and provenance limitations explicit. macOS and larger Kotlin reference experiments remain secondary; use focused retests rather than repeatedly restarting the entire matrix.

## Incremental application capability progression

Use Bazel rules_apple and iSim as the primary upstream sources for incremental reference tests. Declare a parent and one newly introduced technical capability for each runnable increment in `incremental-references.nix`. Prefer unchanged upstream build variants; when using existing upstream resources in a controlled packaging adapter, state explicitly that this does not exercise the upstream build tool. Preserve every inherited file, record the exact delta, and compare independent complete outputs. A multi-feature sample such as HelloCounter is a research candidate until its extra dependencies are audited and isolated; never promote it as a single-variable test. Reuse upstream iSim runtime assertions when applicable; successful exit does not demonstrate resource consumption or UI behavior. Preserve the strict independent SDK and official Apple gates, and extend the registry only with small auditable increments.
