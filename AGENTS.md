## Highest-priority repository instruction: GitHub API only

Push changes directly through the GitHub API, without materializing any files locally. All repository reads, comparisons and edits must remain in memory. Never use local checkouts, downloads, temporary files, filesystem operations, or retrieval tools that automatically create local files or attachments. This prohibition includes automatic side effects. If a tool cannot comply, use a different API method or stop and report the blocker. This requirement takes precedence over all other repository workflow instructions.

# Core objectives

- O1: Compile applications on Linux without proprietary Apple SDKs.
- O2: Compile the same applications using official Apple tools on macOS.
- O3: Determine whether independently compiled outputs are reproducible.
- O4: Determine whether Linux-produced binaries and application payloads are byte-for-byte identical to Apple's outputs.
- O5: Evaluate as many public SDKs, compilers, linkers and application fixtures as practical.
- O6: Identify which combinations succeed, fail or produce different outputs, with sufficient evidence to reproduce the experiment.
- O7: Minimise maintained code by using pinned upstream projects, native Nix functionality and existing testing tools directly.

Everything else must be a necessary dependency of these objectives or be removed. This is a greenfield project: remove abstractions rather than refine them, and do not maintain historical compatibility. Before implementing any testing, building, scheduling, caching or reporting capability, determine whether an upstream project already provides it. If so, consume its implementation directly; never vendor or recreate it.

One route per responsibility. Hestia is the project-managed Nix dependency cache and matrix builder; use locked flake outputs with native Nix upstream substitution. GitHub artifacts transport current-attempt plans, original measured outputs and necessary evidence/results, not dependency closures. Never cache measured application products or proprietary SDKs. Use two fresh independent replicas. Explicit shared-object diagnostics may reuse only independently verified object files from the same run and attempt; retain them separately and never count them as fresh application builds. No synthetic identities in ordinary measurements or reference-derived output rewriting. The explicitly authorised Mold Apple metadata compatibility control may emulate the recorded tool/version at source-build time; keep it separately named, opt-in, and never present its output as genuine Apple linker provenance. Record genuine patches as inputs. Retain raw outcomes, exact comparisons and input identities, not inferred qualification tiers or human-readable reports. Use upstream diagnostics automatically for confirmed byte mismatches; keep additional reduction tools on demand. No Docker; use free hosted runners. No CI activation, workflow dispatch or ci/start.json until explicitly approved.
