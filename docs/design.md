# Design

The project uses declarative Nix dependencies and scenarios, native upstream harnesses and small evidence adapters.

- [Nix](https://nixos.org/manual/nix/stable/) and [Hestia](https://github.com/Mic92/hestia): use native derivations, lock files and dependency matrices rather than custom schedulers.
- [Zephyr Twister](https://docs.zephyrproject.org/latest/develop/test/twister.html): declare scenarios and resolve a replayable plan; do not enumerate unrelated combinations.
- [LLVM lit](https://llvm.org/docs/TestingGuide.html), [Mold](https://github.com/rui314/mold-macho) and [Apple ld64](https://github.com/apple-oss-distributions/ld64): reuse upstream discovery, fixtures and assertions.
- [Reproducible Builds](https://reproducible-builds.org/tools/): separate environmental variation from independent reproduction, and use diffoscope for diagnostics.
- [Web Platform Tests](https://web-platform-tests.org/tools/wptrunner/docs/expectation.html): distinguish expected failures and observed results.

Scientific constraints: pin inputs, independently build each measured output, verify complete evidence from the same attempt, compare exact bytes, keep original and transformed inputs distinct, and never distribute proprietary Apple SDKs. A new source, SDK or fixture must not multiply unrelated runs. No compatibility with historical results or schemas is required.
