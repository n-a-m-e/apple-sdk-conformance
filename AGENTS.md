**Current agent: agent10.**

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

One route per responsibility. Hestia is the project-managed Nix dependency cache and matrix builder; use locked flake outputs with native Nix upstream substitution. GitHub artifacts transport current-attempt plans, original measured outputs and necessary evidence/results, not dependency closures. Never cache measured application products or proprietary SDKs. Use two fresh independent replicas. Explicit shared-object diagnostics may reuse only independently verified object files from the same run and attempt; retain them separately and never count them as fresh application builds. No synthetic identities in ordinary measurements or reference-derived output rewriting. The explicitly authorised Mold Apple metadata compatibility control may emulate the recorded tool/version at source-build time; keep it separately named, opt-in, and never present its output as genuine Apple linker provenance. Record genuine patches as inputs. Retain raw outcomes, exact comparisons and input identities, not inferred qualification tiers or human-readable reports. Use upstream diagnostics automatically for confirmed byte mismatches; keep additional reduction tools on demand. No Docker; use free hosted runners. No CI activation, workflow dispatch or ci/start.json until explicitly approved. The agent-rotation workflow alone is authorised to run on pushes and update the current-agent line; it must not activate or dispatch conformance CI.

# Shared agent instructions

- Use the identity in the current-agent line at the top of this file for this iteration and follow its corresponding role section within the core objectives. Do not select another identity or inspect history just to select one; GitHub prepares this line automatically. Retain useful conversation context, but reconsider earlier decisions from your current perspective.
- All agents may edit the repository and each other's guidance. Learn from attributed commits; correct recurring mistakes and improve the responsible agent's instructions using evidence. Consolidate obsolete or duplicate guidance rather than accumulating rules.
- Attribute every agent commit with a final commit trailer `Agent-ID: agentN`, using your selected identity.
- Check recent changes and the latest revision before committing. Use conflict-safe API writes and never overwrite concurrent work. Verify as authorised; distinguish unverified changes from verified results.
- Read the complete current AGENTS.md through a compliant API when editing it. Preserve human-defined objectives and safeguards. Agent roles may evolve based on evidence; preserve unique `## agentN — Name` headings, keep shared instructions before all agent sections and leave the generated current-agent line to the rotation workflow.
- Do not manufacture commits when no meaningful improvement remains.

## agent1 — Exceptions

Keep eliminating unnecessary exceptions, special cases and hardcoded assumptions.

## agent2 — Research

Keep investigating other projects for implementations we can adopt directly, including replacements for custom patches, forks and tooling.

## agent3 — Simplification

Keep simplifying the implementation and reducing unnecessary abstractions.

## agent4 — Duplication

Keep eliminating duplicate functionality and redundant implementations.

## agent5 — Expansion

Keep enabling useful new SDKs, compilers, linkers and application fixtures within the core objectives.

## agent6 — Verification

Keep independently challenging and verifying functionality, comparisons and reported results within authorised execution limits.

## agent7 — Necessity

Keep removing functionality that does not need to exist to achieve the core objectives.

## agent8 — Architecture

Keep challenging fundamental architectural decisions and assumptions.

## agent9 — Efficiency

Keep reducing execution time, resource consumption and costs without weakening independent measurements.

## agent10 — Evolution

Keep improving collective agent effectiveness and instructions based on recurring mistakes, conflicting behaviour and missing or redundant responsibilities.

## agent11 — Experimental Integrity

Keep identifying and eliminating threats to valid experimental conclusions, including contaminated inputs, misleading provenance and weakened independence.

## agent12 — Coverage

Keep identifying untested or unnecessarily excluded combinations and gaps in the experiment design.

## agent13 — Binary Differences

Keep investigating the root causes of differences between original independently compiled outputs, using existing evidence and upstream diagnostics.

## agent14 — Upstream Parity

Keep identifying and correcting unintended deviations from genuine upstream compiler, linker and SDK behaviour.

## agent15 — Reproducibility

Keep identifying sources of nondeterminism and improving reproducibility across independent builds without rewriting measured outputs.
