# Design sources
- https://github.com/rust-lang/rust/blob/main/.github/workflows/ci.yml
- https://github.com/bytecodealliance/wasmtime/blob/main/.github/workflows/main.yml
- https://github.com/NixOS/nixpkgs/tree/master/.github/workflows
- https://github.com/NixOS/nix/tree/master/.github/workflows
- https://github.com/Mic92/hestia
- https://github.com/mesonbuild/meson/tree/master/.github/workflows
- https://github.com/emscripten-core/emscripten/tree/main/.github/workflows
- https://github.com/crosstool-ng/crosstool-ng/tree/master/.github/workflows
- https://github.com/WebAssembly/wasi-sdk/tree/main/.github/workflows
- https://llvm.org/docs/TestingGuide.html
- https://docs.zephyrproject.org/latest/develop/test/twister.html
- https://docs.mesa3d.org/ci/
- https://web-platform-tests.org/tools/wptrunner/docs/expectation.html
- https://github.com/KhronosGroup/VK-GL-CTS/tree/main/external/vulkancts/mustpass
- https://ziglang.org/documentation/master/build.html
- https://github.com/kubernetes/test-infra
- https://github.com/kpcyrd/rebuilderd

Keep one plan, worker and report. No independent orchestration per SDK or experiment. Cache tooling only, never use a previous application output as a fresh result. Report each failure stage; future intermittent-failure tracking must retain every attempt. A mandatory list is versioned separately from observed results. New capabilities must have a documented requirement and compatible target declarations. Use upstream regression tools when applicable. First validate the clean branch before expanding it.

## Scaling and fresh evidence

- Rust/Wasmtime: three nested scope levels, with per-SDK scope and per-linker capability requirements rather than named SDK conditionals in the planner.
- Zephyr: every excluded case retains every filter reason; the matrix is derived from the same archived plan.
- WASI SDK/Nix: matrix orchestration stays in one entry workflow; a shared worker processes bounded groups of cases. Each runner group is split into at most 64 shards, with two independent jobs per shard. A new runner class must keep each matrix below GitHub's 256-job limit. Very large suites may need further batching by suite or time budget rather than larger workflows.
- Khronos: explicit versioned mandatory case IDs for each scope; planner validation refuses a silently reduced required list.
- Mesa/WPT: separate missing/invalid evidence, repeated failures, differing failure stages, intermittent outcomes, nonreproducibility and equal outputs with differing recorded environments. Expectations remain advisory; no historical baselines.
- Rebuilderd: exact original object, executable and complete archive comparisons using cmp and SHA-256. Read-only Mach-O diffs are diagnostic.
- Kubernetes: the report records fresh run and attempt identity; future dashboards may consume these reports, not historical main artifacts.
- Hestia: cache only dependencies/tool closures if adopted, not final application or regression output. No cache service added.
- Workflow activation remains deliberate: no ci/start.json, no dispatch. The plan checker is pure Nix evaluation. No fresh builds have yet been performed for this integration.

### Additional upstream workflow examples

The GitHub API directory inventory provides concrete layout references:
- Meson: macos.yml, windows.yml, nonnative.yml and nightly.yml distinguish host coverage and cadence.
- Emscripten: ci.yml handles general CI; rebaseline-tests.yml is distinct from ordinary testing.
- Crosstool-NG: build-toolchains.yml and continuous-integration-workflow.yml separate cross-toolchain generation from general CI.
- Hestia: ci.yml, gc.yml and perf.yml distinguish ordinary checks, maintenance and performance.
- LLVM: this repository has many unrelated compiler/tool-specific workflows; use its existing lit suite and FileCheck rather than copying its workflow count.

No workflow file is added by this change. Nix, shell, and Python execution are deliberately deferred until authorized activation; these files still require validation.

The compiler registry is independent of the linker registry. Case identities include both pins; native reference lookup uses their declared baselines. This separates compiler reproducibility from linker-only comparisons. The worker records the selected compiler definition as provenance. Initially there are two compiler definitions; adding experimental compiler versions remains a registry change.
