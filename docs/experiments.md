# Experiments

Select smoke, full or experimental scope for cumulative routine scenarios in ci/scenarios.nix and ci/regression-scenarios.nix. On an experiment/<topic> branch use experiment.example.nix as the starting point for experiment.nix and choose focused. Declare exact cases, upstream regression tests and ordered local or hash-pinned remote patches. Runtime controls are explicit and restricted to the selected patches. Linker and compiler-suite selections use upstream CMake and lit; select explicit tests or native directory discovery. Native lit schedules tests within each replica.

Hestia is the sole project-managed Nix dependency cache; every conformance run requires a reviewed native flake.lock. GitHub artifacts retain measured results, not dependency closures. Original payload and object equality remain independent observations.

No execution until explicitly authorised. Use upstream diffoscope and C-Reduce on retained evidence when necessary, not permanent workflows. Select the upstream classic linker tests with `regressions = [{ linker = "cctools"; }];` in a focused experiment; the shared regression workers invoke the original Makefiles.

Select larger upstream native applications with `officialApps = [ "padmint" ];` in a focused experiment. The shared workers build two replicas. These native-only cases do not assert Linux equivalence.

To compare candidate and control variants, select both as cases. Their verified hashes and retained original files are sufficient; no extra comparison declaration is needed. Results report independent equality and Apple equality without a qualification taxonomy. Each Apple comparison records all available replica pairs even when another product differs or an input identity differs. A null observation means insufficient evidence; false means a measured difference. The experimental scope varies all registered Clang versions with a fixed SDK and linker, and includes packaged and pristine linker controls with a fixed compiler.

Explicit SDK/linker combinations need no capability label or preapproval. Select the combination and let the compiler/linker establish whether it works. Scope names select scenario catalogs only.
