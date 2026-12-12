# Design

The project uses declarative Nix dependencies and scenarios, native upstream harnesses and small evidence adapters.

- [Nix](https://nixos.org/manual/nix/stable/) and [Hestia](https://github.com/Mic92/hestia): use native derivations, lock files and dependency matrices rather than custom schedulers.
- [Zephyr Twister](https://docs.zephyrproject.org/latest/develop/test/twister.html): declare scenarios and resolve a replayable plan; do not enumerate unrelated combinations.
- [LLVM lit](https://llvm.org/docs/TestingGuide.html), [Mold](https://github.com/rui314/mold-macho) and [Apple ld64](https://github.com/apple-oss-distributions/ld64): reuse upstream discovery, fixtures and assertions.
- [Reproducible Builds](https://reproducible-builds.org/tools/): separate environmental variation from independent reproduction, and use diffoscope for diagnostics.
- [Web Platform Tests](https://web-platform-tests.org/tools/wptrunner/docs/expectation.html): distinguish expected failures and observed results.

Scientific constraints: pin inputs, independently build each measured output, verify complete evidence from the same attempt, compare exact bytes, keep original and transformed inputs distinct, and never distribute proprietary Apple SDKs. A new source, SDK or fixture must not multiply unrelated runs. No compatibility with historical results or schemas is required.

## Workflow scaling

Retain separate native reference, Linux candidate and regression responsibilities, but share their runner implementation in `.github/actions/run-shard/action.yml`. The immutable plan, not the wrapper workflow, selects the cases. A worker validates the current run and attempt before reading cases; only Linux workers may consume dependency caches, and only explicitly aligned candidates retrieve reference artifacts. A failed requested dependency preparation blocks dependent workers; the independent verifier still reports missing evidence.

Use Rust-style scope-specific generated matrices, Zephyr-style explicit scenarios, native LLVM lit discovery and Khronos-style mandatory case contracts. Prefer existing test harnesses over introducing another execution engine. Keep independent builds and verification separate from diagnostic tooling. Add new suites through declarative registration and an upstream adapter where practical; do not add one workflow per experiment or keep obsolete workflow interfaces.

Official app routes, host selection, Java requirements and intermediate evidence policy are declared in `ci/official-references.nix`, separate from source locks. Mold runtime modes, native harness arguments and host requirements are declared in `tests/mold-macho.json`. Both use generated matrices rather than duplicating reference names or modes in workflow and shell conditionals. These are intentionally narrow Nix functions, not a new scheduling framework.

The native package set in `ci/packages.nix` is shared by flake package exports, the dependency planner and worker builds. SDK stages are ordinary named packages (`sdk-<id>-<target>-original`, `-compiled`, `-linked`); no application products enter dependency caches. After the initial lock is reviewed, the same package names can be built directly via `nix build .#<name>`.

Structural checks enforce the declared scenarios, mandatory qualification contracts, available package names and explicit invalid-case rejection. Unselected registry entries are reported rather than prohibited: registering an additional component must not force changes to routine experiments. No checks require a fixed historical number of cases or duplicate the specific routes in the mandatory contract.

LLVM regressions fetch the immutable upstream source tree with Nix and run the source revision's own `llvm/utils/lit/lit.py` directly. The original Mach-O tests, local configuration and Inputs directory are referenced without vendoring or reconstructing fixtures. The standalone site adapter points lit at independently packaged tools; it is retained until a native upstream CMake site configuration can be qualified. Source NAR identity and native XUnit output are retained as evidence. Full-tree fetching may increase initial transfer size, but avoids individual file fetches and supports tests with arbitrary upstream fixture dependencies.

SDK patch application uses Nixpkgs `applyPatches` with cacheable outputs and the existing byte-preserving copy policy. Scalino invokes its upstream flake function directly, with no unused local mirror definitions. The standalone SDK stub probe uses the pinned Nixpkgs Apple libtapi executable output (Linux supported); the cctools port continues using its port-specific dependencies because Nixpkgs' native cctools package declares Darwin-only platforms. Probe evidence records the selected TAPI executable identity. These are fresh, unqualified integrations until execution is authorised.

LLVM's native JSON report is authoritative for exact result codes (PASS, XFAIL, XPASS, UNSUPPORTED and other upstream codes). Do not infer a pass from the absence of an XML failure element. Only PASS qualifies; expected failures remain observations. Keep native JSON and XUnit reports unchanged under report/upstream, and generate only project-specific comparison/qualification results in the aggregate report. Focused experiments may select safe upstream test paths beyond the permanent qualification catalog without changing the harness or routine scenarios.

Independent verification writes a same-attempt list of differing, comparable payload pairs with their verified hashes. Optional diagnostics consume this list, recheck the selected payload bytes and call upstream diffoscope directly on the complete archive. The verifier does not invoke diagnostic tools or run again in the diagnostic job. Diagnostics are bounded to twelve pairs and ninety seconds per pair; they do not determine qualification.

The independent verifier uses pinned LLVM objdump and the existing FileCheck assertions directly against the retained executable, not a local Mach-O parser or worker-provided inspection text. Exact equality is still checked with cmp. Detailed load-command differences belong to upstream diffoscope reports; no separate metadata-equality field is needed in the qualification output.

Use native Nix `builtins.fetchTree` directly for pinned GitHub references. Native `buildEnv` packages in the common package set provide the worker, verifier, classic regression and reduction command-line environments. CI invokes those packages with `nix shell`, the development shell shares the worker package, and Hestia prepares the identical worker environment closure. Environment composition does not activate compiler setup hooks or cache measured application outputs. Flake lock generation remains a separate deliberate operation.

Native lit directory discovery is a focused research option. The independent verifier checks the discovered inventory against the native JSON results and requires complete, reproducible regression outcomes; failed setup and missing reports cannot count as measured regressions. Routine qualification retains the explicit required tests. No local recursive test discovery or regex filtering engine is introduced.

A resolved plan now contains only validated explicit application cases and regression requests. Invalid combinations fail during Nix evaluation with the case ID and concrete reasons; rejected rows, selected flags and always-zero exclusion counts are not transported. There is no compatibility layer for the superseded plan format.

The upstream LLD site pilot delegates generation to upstream CMake's standalone build interface, using a Nix development shell inheriting Nixpkgs' native LLD build inputs. Only configuration is performed; the test site points to the already selected LLD driver package. The pilot is limited to the matching LLVM22 upstream control to avoid conflating LLD_IN_TEST / LLD_VERSION semantics with patched-linker results. No additional workflow or local test suite is introduced.

Compiler-suite research consumes the pinned LLVM test-suite through its existing CMake and lit interfaces. It shares the regression matrix, same-attempt identity, evidence manifest, native report retention and independent verifier. The first selection is ARM64 floating-point classification using the public MiniDarwin linked sysroot. The verifier compares exact executable bytes, not upstream normalized hashes. It is focused research, not runtime or Apple equivalence qualification.
