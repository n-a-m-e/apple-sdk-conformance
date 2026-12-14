# Objectives

- compilation (2): Compile applications on Linux without proprietary Apple SDKs.
- reference: Compile the same applications using official Apple tools on macOS.
- reproducibility (2): Determine whether independently compiled outputs are reproducible.
- parity (3): Determine whether Linux-produced binaries and application payloads are byte-for-byte identical to Apple's outputs.
- coverage (2): Evaluate as many public SDKs, compilers, linkers and application fixtures as practical.
- evidence: Record which combinations succeed, fail or differ, with sufficient evidence to reproduce experiments.
- minimalism (3): Minimise maintained code using pinned upstream projects, native Nix and existing testing tools.

# Focus

- exceptions (3): Eliminate unnecessary special cases and hardcoded assumptions.
- research (3): Adopt upstream implementations and remove unnecessary patches, forks and tooling.
- simplification (3): Reduce implementation complexity and unnecessary abstractions.
- duplication (2): Eliminate redundant implementations and functionality.
- expansion: Enable additional SDKs, compilers, linkers and application fixtures.
- verification (2): Independently verify functionality, comparisons and results within authorised execution limits.
- necessity (2): Remove functionality unrelated to the objectives.
- architecture: Challenge fundamental architectural decisions and assumptions.
- efficiency (2): Reduce resource use, execution time and costs without weakening independent measurements.
- refinement: Improve collective direction using evidence of recurring mistakes and conflicting guidance.
- integrity (2): Eliminate threats to experimental validity, independence and genuine provenance.
- coverage: Identify untested or unnecessarily excluded combinations and experiment gaps.
- differences (2): Investigate root causes of byte differences using original outputs and upstream diagnostics.
- upstream: Correct unintended deviations from genuine upstream compiler, linker and SDK behaviour.
- determinism (2): Remove nondeterminism without rewriting measured outputs.
