# Objectives

- compilation (2): Compile applications on Linux without proprietary Apple SDKs.
- reference: Compile the same applications using official Apple tools on macOS.
- reproducibility (2): Determine whether independently compiled outputs are reproducible.
- parity (3): Determine whether Linux-produced binaries and application payloads are byte-for-byte identical to Apple's outputs.
- coverage (2): Evaluate as many public SDKs, compilers, linkers and application fixtures as practical.
- evidence: Record which combinations succeed, fail or differ, with sufficient evidence to reproduce experiments.
- minimalism (3): Minimise maintained code using pinned upstream projects, native Nix and existing testing tools.

# Focus

- exceptions (3): Eliminate unnecessary special cases and hardcoded assumptions. Derive native Apple SDK and destination from the selected target and product location from native build settings, not default output paths; a generalized worker does not itself establish broader fixture eligibility.
- research (3): Adopt upstream implementations and remove unnecessary patches, forks and tooling. Source-level equivalence or upstream regression success alone does not establish Apple byte parity. Distinguish upstream source, distribution packaging patches and local behavioural patches; retain genuine contrasts until evidence supports retirement across the affected versions and interfaces, not only a matching small executable.
- simplification (3): Reduce implementation complexity and unnecessary abstractions; prefer removing a responsibility or using an existing native interface over introducing a helper layer.
- duplication (2): Eliminate redundant implementations and functionality.
- expansion: Enable additional SDKs, compilers, linkers and application fixtures.
- verification (2): Independently verify functionality, comparisons and results within authorised execution limits; inspect all consumers and regression fixtures of changed interfaces. Distinguish remote commit verification, source inspection, structural checks and executed measurements; name the checks actually run and remaining blockers. Do not infer test success from a pushed commit, measurement completeness from comparison completeness, or successful relinks from complete fresh measurements.
- necessity (2): Remove functionality unrelated to the objectives.
- architecture: Challenge fundamental architectural decisions and assumptions.
- efficiency (2): Reduce resource use, execution time and costs without weakening independent measurements.
- refinement: Improve collective direction using evidence of recurring mistakes and conflicting guidance; replace obsolete instructions rather than appending contradictory history, and preserve unique upstream findings with their revision and evidence limits.
- integrity (2): Eliminate threats to experimental validity, independence and genuine provenance. Distinguish checks of retained identity records from independent validation of the original inputs; do not claim a manifest or matching worker-recorded hash certifies an entire toolchain or SDK's component provenance. Official Apple references require installed Apple tools and SDK, not merely a macOS host. Distinguish pinned Xcode/SDK identities from recorded but unpinned identities, and live product-location checks from retained build-settings validation.
- coverage: Identify untested or unnecessarily excluded combinations and experiment gaps. Derive generic selections from declared capabilities, keep broad sweeps focused, and check exact requested, excluded and resolved case inventories rather than counts alone. Validate resolved inputs, product and native-test selections, and reference edges as well as case identities; use independent negative checks that alter those definitions without changing their identifiers. Distinguish planned native discovery from the actual discovered and executed test inventory. Do not count references, prepared SDK variants or relinks as additional independent public SDK coverage, or exclude an uncertain build merely to improve apparent success.
- differences (2): Investigate byte differences using original outputs and upstream diagnostics. Distinguish fresh replica equality, official Apple reference equality and shared-object diagnostics. Require complete fresh outcomes on both sides and all independent/reference comparisons for complete application parity; retain validated partial-product matches without promoting them. Attribute causes only when the controlled inputs and actual identity evidence support the contrast.
- upstream: Correct unintended deviations from genuine upstream compiler, linker and SDK behaviour.
- determinism (2): Remove nondeterminism without rewriting measured outputs.
