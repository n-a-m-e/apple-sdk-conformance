# Experiments and test scopes

Routine scenarios in `ci/scenarios.nix` declare fixture, target, SDK, compiler and linker groups. The planner adds required native references and rejects invalid combinations. Smoke tests basic assembly and Handmade C with native Apple and Mold/MiniDarwin; full adds classic and LLVM22 routes, additional SDKs and native Objective-C; experimental adds the remaining LLVM versions and resource fixtures. All routine cases use original link inputs (SDK retargeting remains explicitly labelled). The two synthetic/aligned smoke requirements are no longer routine requirements.

On an `experiment/<topic>` branch, copy `experiment.example.nix` to `experiment.nix`. Specify an exact case list, optional local or hash-pinned upstream patches, compatibility feature selection and regression tests. Synthetic Mold and reference-derived stub alignment are focused diagnostics only. They do not establish genuine Apple equality.

## Upstream suites

- LLVM lit: common four-test cross-version subset and 23 matching-release LLVM22/23 tests, including YAML Mach-O fixtures. Native lit sharding and FileCheck; no vendored tests.
- Mold: upstream Cargo integration harness for native and simulator tests.
- Classic ld64: two public relocatable tests, using upstream Makefiles.
- SDK capabilities: twelve public header/API/ABI probe groups and limited symbol-link/TAPI observations.
- Official apps: six upstream native build routes under one explicit policy.
- Reprotest: controlled path, timezone and umask variations.
- Reduction: C-Reduce same-host differential investigation; not cross-host Apple equivalence.

Dependency caching currently offers ordinary substitution, store cache, serial Hestia and an opt-in native Hestia matrix. Consolidate to the matrix after it is qualified; a reviewed core flake lock is needed. Evidence files and canonical archives use common integrity and packaging helpers. Diagnostics do not change qualification.

Inspect the plan using `nix eval --json --file ci/plan.nix --argstr scope smoke`; run structural checks using `nix eval --json --file ci/check-plan.nix` when execution is authorised. No historical results are imported. All suites need fresh validation before any qualification claim.
