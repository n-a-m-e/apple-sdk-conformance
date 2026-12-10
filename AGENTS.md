# Repository instructions

Follow the permanent architectural rules in [README.md](README.md#permanent-architectural-rules) for every change. They are mandatory project requirements, not optional preferences.

- Keep this repository almost entirely declarative Nix definitions, GitHub Actions workflows and supporting declarative metadata/documentation.
- Before adding implementation code, check whether Nixpkgs, an upstream build system or a maintained upstream action already provides the functionality.
- Fetch pinned upstream sources at build time. Never vendor reference apps or SDKs, implement a compiler/SDK or comparison engine, introduce Docker, self-hosted runners or paid infrastructure. Do not add Git submodules without a documented necessity.
- Generate compatibility status from CI evidence. Prefer a single declarative source of truth for reference and SDK definitions and derive execution matrices. Do not hand-maintain a compatibility result table.
- Keep any necessary shell/Python glue minimal; prefer existing declarative alternatives, and document why an adapter is needed.
- Use independent clean builds and strict complete-payload comparisons. Never count missing evidence, mixed toolchains or normalized diagnostic results as a successful official Apple reference. Record source revisions, toolchain and runner provenance, hashes and linked CI evidence. Keep failures visible.
- Do not introduce CommonGround-specific code or make changes to the CommonGround repository as part of this project.
- Use standard free GitHub-hosted runners only. Do not enable paid services or deploy infrastructure.
- Keep changes small and reviewable. Inspect actual workflow outcomes before claiming success.

## Existing consolidation work

The current workflows contain duplicated reference job lists and inline shell orchestration from initial experiments. These are execution definitions, not a manually maintained compatibility results matrix. Consolidate them into a single declarative registry and reuse existing tooling as the next appropriate refactor, preserving verified reference evidence and strict comparison gates. Do not disrupt running experiments merely to restructure files.

## Primary development priority

Extend the automatically generated application × SDK × target matrix (`application-matrix.nix`) and its actual CI evidence. Add reference identity and SDK capability declarations rather than pairwise compatibility tables. Prioritise adding real upstream application build routes for applicable untested combinations. Report unsupported targets, provenance blocks, missing adapters, failed builds, strict reproducibility, cross-Apple byte equality and runtime validation distinctly. Never promote component-only results to whole-app compatibility. Reuse existing workflows and standard tools; retain historic failures and do not relax any qualification gate.
