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
