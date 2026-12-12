# Core objectives
1. Compile applications on Linux using public SDKs, compilers and linkers; never export proprietary Apple SDKs.
2. Compile the same inputs using official Apple tools on macOS.
3. Build two fresh independent replicas of every measured case.
4. Compare original objects, executables and complete unsigned payloads byte for byte.
5. Evaluate many explicitly selected public SDKs, compilers, linkers and upstream fixtures.
6. Retain machine-readable outcomes and sufficient immutable input identity and evidence to reproduce the experiment.
7. Minimise maintained code: delegate to pinned upstream projects, Nix, Hestia and native GitHub Actions.

One route per responsibility. Hestia is the project-managed Nix dependency cache and matrix builder; use locked flake outputs with native Nix upstream substitution. GitHub artifacts transport current-attempt plans, original measured outputs and necessary evidence/results, not dependency closures. Never cache measured application products or proprietary SDKs. Remove custom cache proofs, human-readable reports, automated diagnostics, runtime and SDK-wide capability frameworks. Investigate differences using upstream tools on demand. Keep genuine linker patches as explicitly identified inputs; no synthetic identities or reference-derived output rewriting. No historical compatibility, no vendoring upstream code, no Docker. Use free hosted runners. No CI activation, workflow dispatch or ci/start.json until explicitly approved. Add functionality only when it advances the objectives.
